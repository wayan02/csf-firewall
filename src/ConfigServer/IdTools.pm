# #
#   CSF-ID extras
#
#   Tambahan untuk fork CSF-ID. Dipisah dari csf.pl supaya mudah digabung
#   dengan upstream.
#
#       csf --confirm                Keluar dari mode TESTING
#       csf --ui on|off|status       Aktif/nonaktifkan UI web
#       csf --uiallow IP [durasi]    Izinkan IP mengakses UI (sementara)
#       csf --uideny IP              Cabut izin IP untuk UI
#       csf --cfonly on|off|update|status
#                                    80/443 hanya untuk IP Cloudflare
#       csf --sshsync [--prune]      Samakan port SSH firewall dengan sshd
#       csf --vpn openvpn|wireguard on|off|status [port] [subnet]
#
#   Semua fungsi murni (parsing, validasi) bisa diuji tanpa root:
#   lihat tests/module_idtools.t
# #

package ConfigServer::IdTools;

use strict;
use warnings;
use Socket qw( inet_pton AF_INET AF_INET6 );
use File::Copy ( );

our $VERSION = '1.00';

# #
#   Path. Bisa ditimpa lewat environment untuk pengujian.
# #

sub path_conf     { $ENV{CSFID_CONF}     || '/etc/csf/csf.conf' }
sub path_allow    { $ENV{CSFID_ALLOW}    || '/etc/csf/csf.allow' }
sub path_state    { $ENV{CSFID_STATE}    || '/var/lib/csf' }
sub path_sshd     { $ENV{CSFID_SSHD}     || '/etc/ssh/sshd_config' }
sub path_post     { $ENV{CSFID_POST}     || '/usr/local/csf/bin/csfpost.sh' }
sub path_uidir    { $ENV{CSFID_UIDIR}    || '/etc/csf/ui' }
sub path_sysctl   { $ENV{CSFID_SYSCTL}   || '/etc/sysctl.d/99-csf-vpn.conf' }
sub bin_csf       { $ENV{CSFID_CSF}      || '/usr/sbin/csf' }

# #
#   Utilitas file
# #

sub slurp_lines
{
    my ( $file ) = @_;
    open( my $fh, '<', $file ) or return ( );
    my @l = <$fh>;
    close $fh;
    chomp @l;
    return @l;
}

# Tulis atomik: tulis file sementara lalu rename, mode dipertahankan.
sub write_lines
{
    my ( $file, @lines ) = @_;
    my $tmp  = "$file.idtools.$$";
    my $mode = ( stat $file )[2];
    open( my $fh, '>', $tmp ) or die "tidak bisa menulis $tmp: $!\n";
    print $fh map { "$_\n" } @lines;
    close $fh or die "gagal menutup $tmp: $!\n";
    chmod( ( defined $mode ? $mode & 07777 : 0600 ), $tmp );
    rename( $tmp, $file ) or die "gagal rename $tmp: $!\n";
    return 1;
}

# Cadangan sekali per proses: satu perintah csf bisa memanggil conf_set
# berkali-kali, dan cadangan harus berisi keadaan SEBELUM perintah itu.
my %backed_up;
sub backup_once
{
    my ( $file ) = @_;
    return if $ENV{CSFID_NOBACKUP} or $backed_up{ $file }++;
    # csf.conf berisi UI_PASS: cadangan tidak boleh lebih terbuka dari aslinya
    my $old = umask( 0077 );
    my $ok  = File::Copy::copy( $file, "$file.bak-idtools" );
    umask( $old );
    my $mode = ( stat $file )[2];
    chmod( ( $mode & 07777 ), "$file.bak-idtools" ) if $ok and defined $mode;
}

# Kunci eksklusif satu perintah CSF-ID: timer dan perintah manual tidak boleh
# menulis csf.conf/csf.allow bersamaan (update hilang). Dilepas saat proses selesai.
my $lock_fh;
sub take_lock
{
    return 1 if $lock_fh or $ENV{CSFID_NOLOCK};
    my $f = path_state( ) . '/idtools.lock';
    open( $lock_fh, '>>', $f ) or return 1;          # tanpa direktori state (uji): lewati
    chmod 0600, $f;
    require Fcntl;
    flock( $lock_fh, Fcntl::LOCK_EX( ) ) or die "tidak bisa mengunci $f: $!\n";
    return 1;
}

# Lepas kunci sebelum menjalankan proses anak yang juga memakai perintah CSF-ID
# (mis. postinst paket memanggil 'csf --sshsync'); bila tidak, keduanya saling menunggu.
sub release_lock
{
    if ( $lock_fh ) { close $lock_fh; undef $lock_fh }
    return 1;
}

# #
#   csf.conf: baca dan ubah satu nilai
# #

sub conf_get
{
    my ( $key, $file ) = @_;
    $file ||= path_conf( );
    for my $l ( slurp_lines( $file ) )
    {
        next if $l =~ /^\s*#/;
        return $1 if $l =~ /^\s*\Q$key\E\s*=\s*"([^"]*)"/;
    }
    return undef;
}

sub conf_set
{
    my ( $key, $val, $file ) = @_;
    $file ||= path_conf( );
    die "nilai tidak valid untuk $key\n" if $val =~ /["\r\n]/;
    my @lines = slurp_lines( $file );
    my $found = 0;
    for my $l ( @lines )
    {
        next if $l =~ /^\s*#/;
        if ( $l =~ /^(\s*\Q$key\E\s*=\s*)"[^"]*"(.*)$/ )
        {
            $l = "$1\"$val\"$2";
            $found++;
        }
    }
    die "kunci $key tidak ditemukan di $file\n" unless $found;
    backup_once( $file );
    write_lines( $file, @lines );
    return 1;
}

# #
#   Daftar port "a,b,c": tambah/hapus tanpa duplikat
# #

sub list_has    { my ( $s, $p ) = @_; return scalar grep { $_ eq $p } split( /,/, $s // '' ) }
sub list_add
{
    my ( $s, @add ) = @_;
    my @cur = grep { length } split( /,/, $s // '' );
    my %seen = map { $_ => 1 } @cur;
    for my $p ( @add ) { push @cur, $p unless $seen{$p}++ }
    return join( ',', sort { _portkey( $a ) <=> _portkey( $b ) } @cur );
}
sub list_del
{
    my ( $s, @del ) = @_;
    my %d = map { $_ => 1 } @del;
    return join( ',', grep { length and !$d{$_} } split( /,/, $s // '' ) );
}
sub _portkey { my ( $p ) = @_; $p =~ /^(\d+)/ ? $1 : 0 }

# #
#   Validasi
# #

sub valid_port { my ( $p ) = @_; return ( defined $p and $p =~ /\A\d{1,5}\z/ and $p >= 1 and $p <= 65535 ) ? 1 : 0 }

sub valid_ip
{
    my ( $ip ) = @_;
    return 0 unless defined $ip and $ip =~ /\A[0-9a-fA-F:.]+\z/;
    return 4 if inet_pton( AF_INET, $ip );
    return 6 if $ip =~ /:/ and inet_pton( AF_INET6, $ip );
    return 0;
}

# CIDR atau IP tunggal. Mengembalikan 4, 6, atau 0.
sub valid_cidr
{
    my ( $c ) = @_;
    return 0 unless defined $c and $c =~ m{\A([0-9a-fA-F:.]+)(?:/(\d{1,3}))?\z};
    my ( $ip, $len ) = ( $1, $2 );
    my $v = valid_ip( $ip ) or return 0;
    if ( defined $len )
    {
        return 0 if $v == 4 and $len > 32;
        return 0 if $v == 6 and $len > 128;
    }
    return $v;
}

# "30m", "2h", "1d", "3600" -> detik
sub parse_duration
{
    my ( $d ) = @_;
    return 3600 unless defined $d and length $d;
    return undef unless $d =~ /\A(\d+)([smhd]?)\z/i;
    my ( $n, $u ) = ( $1, lc $2 );
    my %m = ( '' => 1, s => 1, m => 60, h => 3600, d => 86400 );
    my $s = $n * $m{$u};
    return ( $s >= 60 and $s <= 30 * 86400 ) ? $s : undef;
}

# #
#   SSH: ambil port dari sshd_config (dan Include). Default 22.
# #

sub parse_sshd_ports
{
    my ( $file, $depth ) = @_;
    $file  ||= path_sshd( );
    $depth ||= 0;
    return ( ) if $depth > 3;
    my @ports;
    for my $l ( slurp_lines( $file ) )
    {
        $l =~ s/^\s+//;
        next if $l =~ /^#/ or $l eq '';
        if ( $l =~ /^Port\s+(\d+)\s*(?:#.*)?$/i and valid_port( $1 ) )
        {
            push @ports, $1 + 0;
        }
        elsif ( $l =~ /^Include\s+(.+?)\s*$/i )
        {
            for my $pat ( split /\s+/, $1 )
            {
                $pat = "/etc/ssh/$pat" unless $pat =~ m{^/};
                push @ports, parse_sshd_ports( $_, $depth + 1 ) for sort glob( $pat );
            }
        }
        elsif ( $l =~ /^Match\b/i ) { last }    # sesudah Match bukan global lagi
    }
    return @ports;
}

# Port dari keluaran `ss -H -ltnp`: hanya proses sshd/dropbear.
sub parse_ss_ports
{
    my ( $text ) = @_;
    my @p;
    for my $l ( split /\n/, $text // '' )
    {
        next unless $l =~ /"(?:sshd|dropbear)/;
        next unless $l =~ /^\S+\s+\d+\s+\d+\s+\S*?:(\d+)\s/;
        push @p, $1 + 0 if valid_port( $1 );
    }
    return @p;
}

# Port dari `systemctl show ssh.socket -p Listen` (Ubuntu memakai socket activation).
sub parse_socket_listen
{
    my ( $text ) = @_;
    my @p;
    for my $l ( split /\n/, $text // '' )
    {
        next unless $l =~ /^Listen=/;
        push @p, $1 + 0 while $l =~ /:(\d+) \(Stream\)/g and valid_port( $1 );
    }
    return @p;
}

# 1 bila tidak ada sumber yang menyebut port dan 22 hanya tebakan.
our $PORTS_FALLBACK = 0;

sub sshd_ports
{
    $PORTS_FALLBACK = 0;
    my @all = parse_sshd_ports( );
    unless ( $ENV{CSFID_NOEXT} )
    {
        push @all, parse_ss_ports( _capture( '/usr/bin/ss', '-H', '-ltnp' ) ) if -x '/usr/bin/ss';
        push @all, parse_socket_listen( _capture( '/usr/bin/systemctl', 'show', 'ssh.socket', '-p', 'Listen' ) )
            if -x '/usr/bin/systemctl';
    }
    my %seen;
    my @p = grep { !$seen{$_}++ } @all;
    $PORTS_FALLBACK = @p ? 0 : 1;
    return @p ? @p : ( 22 );
}

# #
#   Jalankan perintah tanpa shell
# #

sub run
{
    my ( @cmd ) = @_;
    return system( @cmd ) == 0;
}

sub restart_csf { return run( bin_csf( ), '-r' ) }

# Konfigurasi sudah ditulis sebelum restart. Bila restart gagal, beri tahu dengan jelas
# dan keluar dengan status gagal (unit systemd akan ditandai gagal).
sub restart_csf_checked
{
    restart_csf( ) or die "csf -r gagal: konfigurasi sudah diubah tetapi belum diterapkan.\n"
                        . "Perbaiki masalahnya (baca pesan galat di atas), lalu jalankan 'csf -r'.\n";
    return 1;
}

# #
#   SSH sync
# #

sub do_sshsync
{
    take_lock( );
    my ( $prune ) = @_;
    my @ports = sshd_ports( );
    my $state = path_state( ) . '/sshsync.state';
    my %added = map { $_ => 1 } grep { /^\d+$/ } slurp_lines( $state );
    my $changed = 0;

    for my $key ( qw( TCP_IN TCP6_IN ) )
    {
        my $cur = conf_get( $key ) // next;
        my $new = list_add( $cur, @ports );
        if ( $prune )
        {
            my %keep = map { $_ => 1 } @ports;
            my %cand = %added;
            # Port 22 bawaan juga dianggap port SSH lama, tetapi HANYA bila deteksi
            # benar-benar menemukan port lain (bukan tebakan), supaya tidak terkunci.
            $cand{22} = 1 unless $PORTS_FALLBACK;
            my @gone = grep { !$keep{$_} } keys %cand;
            $new = list_del( $new, @gone );
        }
        if ( $new ne $cur ) { conf_set( $key, $new ); $changed++ }
    }
    $added{$_} = 1 for @ports;
    if ( $prune ) { %added = map { $_ => 1 } @ports }
    write_lines( $state, sort { $a <=> $b } keys %added ) if -d path_state( );

    print "Port SSH terdeteksi: " . join( ', ', @ports ) . "\n";
    if ( $changed )
    {
        print "Firewall diperbarui, menjalankan csf -r ...\n";
        restart_csf_checked( );
    }
    else { print "Tidak ada perubahan.\n" }
    print "Catatan: port lama tidak dihapus. Gunakan 'csf --sshsync --prune' setelah yakin port baru berfungsi.\n"
        unless $prune;
    print "Peringatan: tidak ada port SSH yang terdeteksi; 22 hanya tebakan, --prune tidak menutup apa pun.\n"
        if $PORTS_FALLBACK;
    return 1;
}

# #
#   Konfirmasi: keluar dari mode TESTING setelah yakin SSH masih tersambung
# #

sub do_confirm
{
    take_lock( );
    my $t = conf_get( 'TESTING' );
    if ( defined $t and $t eq '0' ) { print "Mode TESTING sudah nonaktif.\n"; return 1 }
    conf_set( 'TESTING', '0' );
    unless ( restart_csf( ) )
    {
        conf_set( 'TESTING', '1' );     # jangan keluar dari mode aman bila firewall tidak bisa diterapkan
        die "csf -r gagal; mode TESTING dikembalikan ke aktif. Perbaiki masalahnya lalu ulangi 'csf --confirm'.\n";
    }
    print "Mode TESTING dinonaktifkan. Firewall dan LFD berjalan permanen.\n";
    restart_lfd_best_effort( );
    return 1;
}

# #
#   Cloudflare-only
# #

use constant CF_BEGIN => '# BEGIN csf-cfonly (dikelola oleh csf --cfonly, jangan diedit)';
use constant CF_END   => '# END csf-cfonly';

# Kembalikan hanya baris CIDR valid dari teks mentah. Tolak sisanya.
sub parse_cf_list
{
    my ( $text, $want ) = @_;
    my @out;
    for my $l ( split /\r?\n/, $text // '' )
    {
        $l =~ s/^\s+|\s+$//g;
        next if $l eq '';
        my $v = valid_cidr( $l ) or return ( );   # satu baris buruk = seluruh daftar ditolak
        return ( ) unless $l =~ m{/};
        return ( ) unless $v == $want;
        push @out, $l;
    }
    return @out;
}

sub cf_fetch
{
    my %url = ( 4 => 'https://www.cloudflare.com/ips-v4', 6 => 'https://www.cloudflare.com/ips-v6' );
    my %list;
    for my $v ( 4, 6 )
    {
        my $text = '';
        if    ( -x '/usr/bin/curl' ) { $text = _capture( '/usr/bin/curl', '-fsS', '--max-time', '20', '--proto', '=https', $url{$v} ) }
        elsif ( -x '/usr/bin/wget' ) { $text = _capture( '/usr/bin/wget', '-qO-', '--timeout=20', $url{$v} ) }
        my @l = parse_cf_list( $text, $v );
        return undef unless @l >= 5;     # daftar Cloudflare resmi jauh lebih dari 5
        $list{$v} = \@l;
    }
    return \%list;
}

sub _capture
{
    my ( @cmd ) = @_;
    open( my $fh, '-|', @cmd ) or return '';
    local $/;
    my $o = <$fh>;
    close $fh;
    return $o // '';
}

sub cf_cache_file { path_state( ) . '/cloudflare-ips.cache' }

sub cf_load_cache
{
    my %l = ( 4 => [ ], 6 => [ ] );
    for my $c ( slurp_lines( cf_cache_file( ) ) )
    {
        my $v = valid_cidr( $c ) or next;
        push @{ $l{$v} }, $c;
    }
    return ( @{ $l{4} } >= 5 ) ? \%l : undef;
}

sub cf_save_cache
{
    my ( $l ) = @_;
    write_lines( cf_cache_file( ), @{ $l->{4} }, @{ $l->{6} } );
}

# Buang blok CF lama dari isi csf.allow
sub strip_cf_block
{
    my ( @lines ) = @_;
    my @out;
    my $in = 0;
    for my $l ( @lines )
    {
        if    ( $l eq CF_BEGIN ) { $in = 1; next }
        elsif ( $l eq CF_END )   { $in = 0; next }
        push @out, $l unless $in;
    }
    return @out;
}

sub cf_block
{
    my ( $l, $ports, $ipv6 ) = @_;
    my @b = ( CF_BEGIN );
    for my $v ( 4, ( $ipv6 ? 6 : ( ) ) )
    {
        for my $c ( @{ $l->{$v} } )
        {
            push @b, "tcp|in|d=$_|s=$c" for @$ports;
        }
    }
    push @b, CF_END;
    return @b;
}

sub cf_status
{
    my @a = slurp_lines( path_allow( ) );
    my $on = grep { $_ eq CF_BEGIN } @a;
    return $on ? 1 : 0;
}

sub do_cfonly
{
    take_lock( );
    my ( $action ) = @_;
    $action //= 'status';
    my @ports = ( 80, 443 );
    my $sf    = path_state( ) . '/cfonly.state';

    if ( $action eq 'status' )
    {
        print cf_status( ) ? "Cloudflare-only: AKTIF (80/443 hanya untuk IP Cloudflare)\n"
                           : "Cloudflare-only: nonaktif\n";
        return 1;
    }

    if ( $action eq 'on' or $action eq 'update' )
    {
        if ( $action eq 'update' and !cf_status( ) )
        {
            print "Cloudflare-only tidak aktif; tidak ada yang diperbarui.\n";
            return 1;
        }
        my $l = cf_fetch( );
        if ( !$l )
        {
            $l = cf_load_cache( );
            die "Gagal mengunduh daftar IP Cloudflare dan tidak ada cache. Tidak ada yang diubah.\n" unless $l;
            print STDERR "Peringatan: unduhan gagal, memakai cache lama.\n";
        }
        else { cf_save_cache( $l ) if -d path_state( ) }

        my $ipv6 = conf_get( 'IPV6' );
        $ipv6 = ( $ipv6 and $ipv6 eq '1' ) ? 1 : 0;

        my @allow = strip_cf_block( slurp_lines( path_allow( ) ) );
        backup_once( path_allow( ) );
        push @allow, cf_block( $l, \@ports, $ipv6 );
        write_lines( path_allow( ), @allow );

        if ( $action eq 'on' )
        {
            # simpan nilai asli supaya 'off' bisa mengembalikan
            my %orig;
            for my $k ( qw( TCP_IN TCP6_IN UDP_IN UDP6_IN ) )
            {
                my $cur = conf_get( $k );
                next unless defined $cur;
                $orig{$k} = $cur;
                conf_set( $k, list_del( $cur, @ports ) );
            }
            write_lines( $sf, map { "$_=$orig{$_}" } sort keys %orig ) if -d path_state( ) and !-e $sf;
        }
        print "Cloudflare-only: " . ( $action eq 'on' ? 'diaktifkan' : 'diperbarui' )
            . " (" . scalar( @{ $l->{4} } ) . " rentang IPv4"
            . ( $ipv6 ? ", " . scalar( @{ $l->{6} } ) . " rentang IPv6" : '' ) . ")\n";
        restart_csf_checked( );
        return 1;
    }

    if ( $action eq 'off' )
    {
        my @allow = strip_cf_block( slurp_lines( path_allow( ) ) );
        write_lines( path_allow( ), @allow );
        my %orig = map { /^(\w+)=(.*)$/ ? ( $1 => $2 ) : ( ) } slurp_lines( $sf );
        for my $k ( qw( TCP_IN TCP6_IN UDP_IN UDP6_IN ) )
        {
            my $cur = conf_get( $k );
            next unless defined $cur;
            # kembalikan 80/443 hanya jika memang ada di nilai asli
            my @back = grep { list_has( $orig{$k}, $_ ) } @ports;
            @back = @ports unless exists $orig{$k};
            conf_set( $k, list_add( $cur, @back ) );
        }
        unlink $sf;
        print "Cloudflare-only: dinonaktifkan. Port 80/443 terbuka untuk semua.\n";
        restart_csf_checked( );
        return 1;
    }

    die "Gunakan: csf --cfonly on|off|update|status\n";
}

# #
#   UI
# #

sub random_password
{
    my $n = shift || 24;
    my @c = ( 'a'..'z', 'A'..'Z', '0'..'9' );
    open( my $fh, '<', '/dev/urandom' ) or die "tidak bisa membaca /dev/urandom\n";
    binmode $fh;
    my $pw = '';
    while ( length $pw < $n )
    {
        read( $fh, my $b, 1 ) or die "gagal membaca /dev/urandom\n";
        my $o = ord $b;
        next if $o >= 248;                  # buang bias modulo (248 = 4*62)
        $pw .= $c[ $o % 62 ];
    }
    close $fh;
    return $pw;
}

sub ui_make_cert
{
    my $d = path_uidir( );
    my ( $crt, $key ) = ( "$d/server.crt", "$d/server.key" );
    -d $d or mkdir( $d, 0700 ) or die "tidak bisa membuat $d: $!\n";
    my $old = umask( 0077 );
    my $ok  = run( ( $ENV{CSFID_OPENSSL} || '/usr/bin/openssl' ), 'req', '-x509', '-nodes', '-newkey', 'rsa:3072', '-days', '825',
                   '-subj', '/CN=csf-ui', '-keyout', $key, '-out', $crt );
    umask( $old );
    die "openssl gagal membuat sertifikat UI\n" unless $ok;
    chmod 0600, $key;
    chmod 0644, $crt;
    return 1;
}

sub restart_lfd { return run( ( $ENV{CSFID_SYSTEMCTL} || '/usr/bin/systemctl' ), 'restart', 'lfd' ) }
sub restart_lfd_best_effort
{
    restart_lfd( ) or print STDERR "Peringatan: lfd gagal direstart (normal bila mode TESTING masih aktif)\n";
    return 1;
}

# Port yang DIBLOKIR peramban (Chrome/Firefox: ERR_UNSAFE_PORT). UI di port ini tidak bisa dibuka.
my %UNSAFE_PORT = map { $_ => 1 } (
    1, 7, 9, 11, 13, 15, 17, 19, 20, 21, 22, 23, 25, 37, 42, 43, 53, 69, 77, 79, 87, 95, 101, 102, 103, 104,
    109, 110, 111, 113, 115, 117, 119, 123, 135, 137, 139, 143, 161, 179, 389, 427, 465, 512, 513, 514, 515,
    526, 530, 531, 532, 540, 548, 554, 556, 563, 587, 601, 636, 989, 990, 993, 995, 1719, 1720, 1723, 2049,
    3659, 4045, 4190, 5060, 5061, 6000, 6566, 6665, 6666, 6667, 6668, 6669, 6679, 6697, 10080 );

use constant UI_DEFAULT_PORT => 8666;

sub unsafe_port { my ( $p ) = @_; return ( defined $p and $UNSAFE_PORT{$p} ) ? 1 : 0 }

# Alamat server untuk URL: dari rute lokal (tanpa menghubungi layanan luar).
sub server_ip
{
    return $ENV{CSFID_SERVERIP} if defined $ENV{CSFID_SERVERIP};
    for my $ip ( '/sbin/ip', '/usr/sbin/ip', '/usr/bin/ip' )
    {
        next unless -x $ip;
        open( my $fh, '-|', $ip, '-4', 'route', 'get', '1.1.1.1' ) or next;
        local $/;
        my $o = <$fh>;
        close $fh;
        return $1 if defined $o and $o =~ /\bsrc\s+(\d+\.\d+\.\d+\.\d+)/;
    }
    return undef;
}

# IP klien SSH yang sedang dipakai (bila ada), untuk contoh perintah --uiallow.
sub ssh_client_ip
{
    my $c = $ENV{SSH_CLIENT} // $ENV{SSH_CONNECTION} // '';
    my ( $ip ) = split ' ', $c;
    return ( defined $ip and valid_ip( $ip ) ) ? $ip : undef;
}

# Cetak alamat dan kredensial UI. Dipakai saat 'on' dan 'status'.
sub print_ui_access
{
    my ( $port ) = @_;
    my $ip = server_ip( );
    print "  URL      : https://" . ( $ip // 'IP-SERVER' ) . ":$port/\n";
    print "  Pengguna : " . ( conf_get( 'UI_USER' ) // '' ) . "\n";
    print "  Password : " . ( conf_get( 'UI_PASS' ) // '' ) . "\n";
    print "  (IP $ip tampak privat; bila server di belakang NAT, pakai IP publik Anda.)\n"
        if defined $ip and $ip =~ /\A(?:10\.|192\.168\.|172\.(?:1[6-9]|2\d|3[01])\.)/;
    print "  Sertifikat self-signed: peramban akan memberi peringatan; itu wajar.\n";
    my $me = ssh_client_ip( ) // 'IP-ANDA';
    print "Port $port tertutup untuk semua IP sampai Anda mengizinkan IP tertentu:\n";
    print "  csf --uiallow $me 1h\n";
}

sub do_ui
{
    take_lock( );
    my ( $action ) = @_;
    $action //= 'status';
    my $port = conf_get( 'UI_PORT' ) || UI_DEFAULT_PORT;

    if ( $action eq 'status' )
    {
        my $on = conf_get( 'UI' );
        if ( $on and $on eq '1' )
        {
            print "UI: AKTIF di port $port (HTTPS)\n";
            print "PERINGATAN: port $port diblokir oleh Chrome/Firefox (ERR_UNSAFE_PORT); UI tidak bisa dibuka di peramban.\n"
                . "            Jalankan 'csf --ui on' untuk memindahkannya ke port " . UI_DEFAULT_PORT . ".\n"
                if unsafe_port( $port );
            print_ui_access( $port );
        }
        else
        {
            print "UI: nonaktif. Aktifkan dengan: csf --ui on\n";
        }
        return 1;
    }

    if ( $action eq 'on' )
    {
        my $user = 'csfadmin';
        my $pass = random_password( 24 );
        if ( unsafe_port( $port ) )
        {
            print "Port UI $port diblokir peramban (ERR_UNSAFE_PORT); dipindahkan ke " . UI_DEFAULT_PORT . ".\n";
            $port = UI_DEFAULT_PORT;
            conf_set( 'UI_PORT', $port );
        }
        ui_make_cert( );                       # kunci unik per server, bukan kunci bawaan repo
        conf_set( 'UI_USER', $user );
        conf_set( 'UI_PASS', $pass );
        conf_set( 'UI',      '1' );
        chmod 0600, path_conf( );               # berisi password UI
        # port UI tidak boleh ada di daftar port terbuka; akses hanya lewat --uiallow
        for my $k ( qw( TCP_IN TCP6_IN ) )
        {
            my $cur = conf_get( $k );
            conf_set( $k, list_del( $cur, $port ) ) if defined $cur and list_has( $cur, $port );
        }
        print "UI diaktifkan (HTTPS). Menerapkan aturan firewall ...\n";
        my $t = conf_get( 'TESTING' );
        STDOUT->flush( );
        # Keluaran 'csf -r' panjang dan akan mendorong informasi login keluar dari layar,
        # jadi alamat dan kredensial dicetak PALING AKHIR (juga bila restart gagal).
        my $okr = restart_csf( );
        restart_lfd_best_effort( );
        print "\n";
        print "PERINGATAN: mode TESTING aktif; firewall dilepas berkala sehingga UI terbuka untuk semua.\n"
            . "            Jalankan 'csf --confirm' dulu, atau matikan UI sampai itu.\n\n"
            if defined $t and $t eq '1';
        print "=== UI CSF siap ===\n";
        print_ui_access( $port );
        print "Lihat lagi kapan saja: csf --ui status\n";
        die "csf -r gagal: konfigurasi sudah diubah tetapi belum diterapkan.\nPerbaiki masalahnya (baca pesan galat di atas), lalu jalankan 'csf -r'.\n" unless $okr;
        return 1;
    }

    if ( $action eq 'off' )
    {
        conf_set( 'UI', '0' );
        conf_set( 'UI_PASS', random_password( 24 ) );    # password lama tidak berlaku lagi
        restart_lfd_best_effort( );
        print "UI dinonaktifkan.\n";
        return 1;
    }

    die "Gunakan: csf --ui on|off|status\n";
}

# LFD punya daftar izin KEDUA di tingkat aplikasi (UI_ALLOW = "1", bawaan): UI hanya melayani
# IP yang tercantum di ui.allow dan langsung menutup koneksi lainnya (browser: CONNECTION_RESET),
# walaupun firewall sudah mengizinkan. Entri yang kita kelola ditandai "# csf-id exp=EPOCH".
sub path_uiallow { path_uidir( ) . '/ui.allow' }

use constant UIALLOW_TAG => '# csf-id exp=';

# Buang entri kelolaan kita yang sudah kedaluwarsa (dan, bila $ip diberikan, entri untuk IP itu).
sub ui_allow_clean
{
    my ( $now, $ip, @lines ) = @_;
    my @out;
    for my $l ( @lines )
    {
        if ( $l =~ /\A(\S+)\s+\Q@{[ UIALLOW_TAG ]}\E(\d+)\s*\z/ )
        {
            next if $2 <= $now;
            next if defined $ip and $1 eq $ip;
        }
        push @out, $l;
    }
    return @out;
}

sub ui_allow_add
{
    my ( $ip, $secs, $now ) = @_;
    $now //= time( );
    my $f = path_uiallow( );
    -d path_uidir( ) or return 0;
    my @lines = slurp_lines( $f );
    # IP yang sudah dicantumkan manual oleh admin tidak diubah
    return 1 if grep { /\A\Q$ip\E(?:\s.*)?\z/ and !/\A\S+\s+\Q@{[ UIALLOW_TAG ]}\E\d+\s*\z/ } @lines;
    @lines = ui_allow_clean( $now, $ip, @lines );
    push @lines, "$ip " . UIALLOW_TAG . ( $now + $secs );
    write_lines( $f, @lines );
    return 1;
}

sub ui_allow_del
{
    my ( $ip, $now ) = @_;
    $now //= time( );
    my $f = path_uiallow( );
    return 1 unless -e $f;
    write_lines( $f, ui_allow_clean( $now, $ip, slurp_lines( $f ) ) );
    return 1;
}

sub do_uiallow
{
    take_lock( );
    my ( $ip, $dur ) = @_;
    die "Gunakan: csf --uiallow IP [durasi, mis. 30m 2h 1d]\n" unless defined $ip;
    die "IP tidak valid: $ip\n" unless valid_ip( $ip );
    my $secs = parse_duration( $dur ) // die "Durasi tidak valid: $dur (pakai 1m sampai 30d, mis. 30m, 2h, 1d)\n";
    my $on   = conf_get( 'UI' );
    die "UI belum aktif. Jalankan: csf --ui on\n" unless $on and $on eq '1';
    my $port = conf_get( 'UI_PORT' ) || UI_DEFAULT_PORT;
    run( bin_csf( ), '-ta', $ip, $secs, '-p', $port, '-d', 'in', 'csf-ui' )
        or die "csf -ta gagal\n";
    # daftar izin di tingkat UI (LFD); tanpa ini UI menutup koneksi walau firewall terbuka
    my $ua = conf_get( 'UI_ALLOW' );
    ui_allow_add( $ip, $secs ) if defined $ua and $ua eq '1';
    print "IP $ip boleh mengakses UI port $port selama $secs detik.\n";
    return 1;
}

sub do_uideny
{
    take_lock( );
    my ( $ip ) = @_;
    die "Gunakan: csf --uideny IP\n" unless defined $ip;
    die "IP tidak valid: $ip\n" unless valid_ip( $ip );
    run( bin_csf( ), '-tra', $ip ) or die "csf -tra gagal\n";
    ui_allow_del( $ip );
    print "Izin sementara untuk $ip dicabut (blokir sementara dari LFD, bila ada, tidak disentuh).\n";
    return 1;
}

# #
#   VPN
# #

use constant VPN_DEFAULT => {
    openvpn   => { port => 1194,  proto => 'udp', iface => 'tun+', subnet => '10.8.0.0/24' },
    wireguard => { port => 51820, proto => 'udp', iface => 'wg+',  subnet => '10.7.0.0/24' },
};

sub vpn_begin { my ( $n ) = @_; return "# BEGIN csf-vpn-$n (dikelola oleh csf --vpn, jangan diedit)" }
sub vpn_end   { my ( $n ) = @_; return "# END csf-vpn-$n" }

sub strip_block
{
    my ( $b, $e, @lines ) = @_;
    my @out;
    my $in = 0;
    for my $l ( @lines )
    {
        if    ( $l eq $b ) { $in = 1; next }
        elsif ( $l eq $e ) { $in = 0; next }
        push @out, $l unless $in;
    }
    return @out;
}

sub vpn_block
{
    my ( $name, $d ) = @_;
    my ( $i, $s ) = ( $d->{iface}, $d->{subnet} );
    # Setiap aturan dicek dulu dengan -C agar tidak ganda bila csfpost dijalankan berulang.
    return (
        vpn_begin( $name ),
        'WANIF=$(ip -4 route get 1.1.1.1 2>/dev/null | sed -n \'s/.* dev \([^ ]*\).*/\1/p\' | head -n1)',
        "iptables -w -C INPUT -i $i -j ACCEPT 2>/dev/null || iptables -w -I INPUT 1 -i $i -j ACCEPT",
        "iptables -w -C OUTPUT -o $i -j ACCEPT 2>/dev/null || iptables -w -I OUTPUT 1 -o $i -j ACCEPT",
        "iptables -w -C FORWARD -i $i -j ACCEPT 2>/dev/null || iptables -w -I FORWARD 1 -i $i -j ACCEPT",
        "iptables -w -C FORWARD -o $i -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT 2>/dev/null || iptables -w -I FORWARD 1 -o $i -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT",
        "if [ -n \"\$WANIF\" ]; then iptables -w -t nat -C POSTROUTING -s $s -o \"\$WANIF\" -j MASQUERADE 2>/dev/null || iptables -w -t nat -A POSTROUTING -s $s -o \"\$WANIF\" -j MASQUERADE; fi",
        vpn_end( $name ),
    );
}

sub do_vpn
{
    take_lock( );
    my ( $name, $action, $port, $subnet ) = @_;
    my $def = VPN_DEFAULT->{ $name // '' } or die "Gunakan: csf --vpn openvpn|wireguard on|off|status [port] [subnet]\n";
    $action //= 'status';
    my %d = %$def;
    if ( defined $port )   { valid_port( $port ) or die "Port tidak valid: $port\n"; $d{port} = $port }
    if ( defined $subnet ) { ( valid_cidr( $subnet ) == 4 and $subnet =~ m{/} ) or die "Subnet tidak valid (contoh 10.8.0.0/24): $subnet\n"; $d{subnet} = $subnet }

    my $post = path_post( );
    my @lines = -e $post ? slurp_lines( $post ) : ( '#!/bin/bash' );
    my $has = grep { $_ eq vpn_begin( $name ) } @lines;

    if ( $action eq 'status' )
    {
        print "$name: " . ( $has ? 'AKTIF' : 'nonaktif' ) . "\n";
        return 1;
    }

    my @keys = $d{proto} eq 'tcp' ? qw( TCP_IN TCP6_IN ) : qw( UDP_IN UDP6_IN );

    if ( $action eq 'on' )
    {
        @lines = strip_block( vpn_begin( $name ), vpn_end( $name ), @lines );
        push @lines, vpn_block( $name, \%d );
        write_lines( $post, @lines );
        chmod 0755, $post;
        for my $k ( @keys )
        {
            my $cur = conf_get( $k );
            conf_set( $k, list_add( $cur, $d{port} ) ) if defined $cur;
        }
        write_lines( path_sysctl( ), 'net.ipv4.ip_forward = 1' );    # hanya IPv4: forwarding IPv6 mematikan RA/SLAAC
        run( ( -x '/usr/sbin/sysctl' ? '/usr/sbin/sysctl' : '/sbin/sysctl' ), '-q', '-p', path_sysctl( ) ) unless $ENV{CSFID_NOSYSCTL};
        print "$name: aturan ditambahkan ($d{iface}, port $d{port}/$d{proto}, subnet $d{subnet}).\n";
        restart_csf_checked( );
        return 1;
    }

    if ( $action eq 'off' )
    {
        @lines = strip_block( vpn_begin( $name ), vpn_end( $name ), @lines );
        write_lines( $post, @lines );
        for my $k ( @keys )
        {
            my $cur = conf_get( $k );
            conf_set( $k, list_del( $cur, $d{port} ) ) if defined $cur;
        }
        print "$name: aturan dihapus. IP forwarding (sysctl) dibiarkan; hapus " . path_sysctl( ) . " bila tidak diperlukan.\n";
        restart_csf_checked( );
        return 1;
    }

    die "Gunakan: csf --vpn openvpn|wireguard on|off|status [port] [subnet]\n";
}

# #
#   Pembaruan dari GitHub Release (csf --update)
#
#   Hanya dijalankan manual oleh pengguna. Mengunduh paket .deb rilis terbaru,
#   memeriksa SHA256, mencadangkan /etc/csf, memasang, lalu menerapkan.
#   Konfigurasi tidak ditimpa (installer memakai --if-missing).
# #

sub path_version  { $ENV{CSFID_VERSION}  || '/etc/csf/version.txt' }
sub path_idversion { $ENV{CSFID_IDVERSION} || '/etc/csf/csfid-version.txt' }
sub update_api    { $ENV{CSFID_UPDATE_API} || 'https://api.github.com/repos/wayan02/csf-firewall/releases/latest' }
sub update_prefix { $ENV{CSFID_UPDATE_PREFIX} || 'https://github.com/wayan02/csf-firewall/releases/download/' }

# "16.04+id2" atau "v16.04-id2" -> ( [16,4], 2 ). Versi tanpa "+idN" (mis. "16.04", pemasangan
# sebelum catatan revisi ada) dianggap revisi 0. undef bila format tidak dikenal.
sub parse_version
{
    my ( $v ) = @_;
    return ( ) unless defined $v;
    $v =~ s/\Av//;
    return ( ) unless $v =~ /\A(\d+(?:\.\d+)*)(?:[+-]id(\d+))?\z/;
    return ( [ split /\./, $1 ], ( $2 // 0 ) + 0 );
}

# -1, 0, 1 seperti <=>; undef bila salah satu tidak bisa dibaca
sub compare_versions
{
    my ( $a, $b ) = @_;
    my ( $ab, $ai ) = parse_version( $a ) or return undef;
    my ( $bb, $bi ) = parse_version( $b ) or return undef;
    my $n = @$ab > @$bb ? scalar @$ab : scalar @$bb;
    for my $i ( 0 .. $n - 1 )
    {
        my $c = ( $ab->[$i] // 0 ) <=> ( $bb->[$i] // 0 );
        return $c if $c;
    }
    return $ai <=> $bi;
}

sub current_version
{
    for my $f ( path_idversion( ), path_version( ) )
    {
        for my $l ( slurp_lines( $f ) )
        {
            $l =~ s/^\s+|\s+$//g;
            return $l if length $l;
        }
    }
    return undef;
}

sub http_get_file
{
    my ( $url, $dest ) = @_;
    die "URL bukan HTTPS: $url\n" unless $url =~ m{\Ahttps://};
    my $curl = $ENV{CSFID_CURL} || '/usr/bin/curl';
    -x $curl or die "curl tidak ditemukan ($curl)\n";
    return run( $curl, '-fsSL', '--proto', '=https', '--max-time', '180', '-A', 'csf-id-update', '-o', $dest, $url );
}

# Ambil info rilis terbaru: { tag, deb_url, sums_url }
sub fetch_latest_release
{
    my ( $tmp ) = @_;
    require JSON::PP;
    my $f = "$tmp/latest.json";
    http_get_file( update_api( ), $f ) or die "Gagal menghubungi GitHub untuk memeriksa rilis terbaru.\n";
    my $raw = join( "\n", slurp_lines( $f ) );
    my $j = eval { JSON::PP::decode_json( $raw ) } or die "Balasan GitHub tidak dapat dibaca.\n";
    my $tag = $j->{tag_name} // '';
    parse_version( $tag ) or die "Format tag rilis tidak dikenal: $tag\n";
    my %url;
    for my $a ( @{ $j->{assets} || [ ] } )
    {
        next unless ref $a eq 'HASH';
        $url{ $a->{name} // '' } = $a->{browser_download_url} // '';
    }
    my $pre = update_prefix( );
    for my $n ( 'csf-id_all.deb', 'SHA256SUMS' )
    {
        my $u = $url{$n} or die "Rilis $tag tidak memuat berkas $n.\n";
        # hanya unduh dari repo ini, bukan dari alamat sembarang yang ada di balasan API
        index( $u, $pre ) == 0 or die "Alamat unduhan di luar repo CSF-ID ditolak: $u\n";
    }
    return { tag => $tag, deb_url => $url{'csf-id_all.deb'}, sums_url => $url{SHA256SUMS} };
}

sub sha256_of
{
    my ( $file ) = @_;
    require Digest::SHA;
    open( my $fh, '<:raw', $file ) or die "tidak bisa membaca $file: $!\n";
    my $d = Digest::SHA->new( 256 );
    $d->addfile( $fh );
    close $fh;
    return $d->hexdigest;
}

# Periksa berkas terhadap isi SHA256SUMS ("<hash>  <nama>")
sub verify_sha256
{
    my ( $file, $name, $sums ) = @_;
    for my $l ( slurp_lines( $sums ) )
    {
        next unless $l =~ /\A([0-9a-fA-F]{64})\s+\*?(\S+)\z/;
        next unless $2 eq $name;
        return lc( $1 ) eq sha256_of( $file ) ? 1 : 0;
    }
    return 0;
}

sub do_update
{
    take_lock( );
    my %o;
    for my $a ( @_ )
    {
        if    ( $a eq '--check' ) { $o{check} = 1 }
        elsif ( $a eq '--yes' or $a eq '-y' ) { $o{yes} = 1 }
        elsif ( $a eq '--force' ) { $o{force} = 1 }
        else  { die "Gunakan: csf --update [--check] [--yes] [--force]\n" }
    }

    my $cur = current_version( ) // '(tidak diketahui)';
    require File::Temp;
    my $tmp = File::Temp::tempdir( 'csf-update-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
    chmod 0700, $tmp;

    print "Versi terpasang : $cur\n";
    my $rel = fetch_latest_release( $tmp );
    print "Rilis terbaru   : $rel->{tag}\n";

    my $cmp = compare_versions( $rel->{tag}, $cur );
    if ( defined $cmp and $cmp <= 0 and !$o{force} )
    {
        print $cmp == 0 ? "Sudah versi terbaru.\n" : "Versi terpasang lebih baru dari rilis terbaru; tidak ada yang dilakukan.\n";
        return 1;
    }
    print "Ada versi yang lebih baru.\n" if defined $cmp and $cmp > 0;
    if ( $o{check} )
    {
        print "Perbarui dengan: csf --update\n" if defined $cmp and $cmp > 0;
        return 1;
    }

    ( -x '/usr/bin/dpkg' or $ENV{CSFID_APTGET} ) or die "Pembaruan otomatis hanya untuk Debian/Ubuntu (.deb). Untuk instalasi dari sumber: git pull lalu sh install.sh di folder src.\n";

    unless ( $o{yes} )
    {
        die "Tidak ada terminal interaktif; tambahkan --yes untuk melanjutkan.\n" unless -t STDIN;
        print "Lanjutkan memperbarui ke $rel->{tag}? Konfigurasi dicadangkan dulu dan tidak ditimpa. [y/N] ";
        my $ans = <STDIN>;
        die "Dibatalkan.\n" unless defined $ans and $ans =~ /\A\s*[yY]/;
    }

    # 1. cadangan
    my $bdir = $ENV{CSFID_BACKUPDIR} || '/root';
    my @t = localtime;
    my $bk = sprintf( '%s/csf-backup-%04d%02d%02d-%02d%02d%02d.tar.gz', $bdir, $t[5] + 1900, $t[4] + 1, @t[ 3, 2, 1, 0 ] );
    my $confdir = $ENV{CSFID_CONFDIR} || '/etc/csf';
    my $old = umask( 0077 );
    my $okb = system( 'tar', '-czf', $bk, '-C', '/', substr( $confdir, 1 ) ) == 0;
    umask( $old );
    $okb or die "Gagal membuat cadangan; pembaruan dibatalkan (tidak ada yang diubah).\n";
    print "Cadangan konfigurasi: $bk\n";

    # 2. unduh dan verifikasi
    my ( $deb, $sums ) = ( "$tmp/csf-id_all.deb", "$tmp/SHA256SUMS" );
    http_get_file( $rel->{deb_url},  $deb )  or die "Gagal mengunduh paket; tidak ada yang diubah.\n";
    http_get_file( $rel->{sums_url}, $sums ) or die "Gagal mengunduh SHA256SUMS; tidak ada yang diubah.\n";
    verify_sha256( $deb, 'csf-id_all.deb', $sums )
        or die "SHA256 paket TIDAK cocok dengan SHA256SUMS; pembaruan dibatalkan (tidak ada yang diubah).\n";
    print "SHA256 paket cocok.\n";

    # 3. pasang
    local $ENV{DEBIAN_FRONTEND} = 'noninteractive';
    my $apt = $ENV{CSFID_APTGET} || '/usr/bin/apt-get';
    release_lock( );     # postinst paket memanggil 'csf --sshsync' yang memakai kunci yang sama
    run( $apt, 'install', '-y', '--reinstall', $deb )    # --reinstall: tanpa ini apt tidak berbuat apa-apa bila versinya sama (--force)
        or die "Pemasangan paket gagal. Konfigurasi Anda tidak diubah oleh pembaruan ini; cadangan: $bk\n";

    # 4. terapkan kode baru
    restart_csf( ) or die "Paket terpasang tetapi 'csf -r' gagal. Baca pesan galat di atas. Cadangan: $bk\n";
    restart_lfd_best_effort( );
    my $new = current_version( ) // '?';
    print "Pembaruan selesai. Versi sekarang: $new\n";
    print "Buka sesi SSH baru untuk memastikan akses masih berfungsi. Pemulihan: lihat README (bagian Memperbarui).\n";
    return 1;
}

1;
