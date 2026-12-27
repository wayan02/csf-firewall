# #
#   CSF-ID: pengelolaan WireGuard (perintah csf-wg)
#
#       csf-wg install [--port N] [--subnet CIDR] [--endpoint HOST] [--dns IP]
#       csf-wg start|stop|restart|status
#       csf-wg add NAMA [--split]      Tambah pengguna (peer) dan buat file klien
#       csf-wg del NAMA                Hapus pengguna
#       csf-wg list                    Daftar pengguna
#       csf-wg show NAMA               Tampilkan lagi konfigurasi klien (+ QR)
#       csf-wg uninstall --yes         Hapus server WireGuard (dengan cadangan)
#
#   Aturan firewall (port, NAT, forwarding) tetap dikelola oleh
#   'csf --vpn wireguard on|off'; modul ini memanggilnya.
#
#   Semua path dan biner bisa ditimpa lewat environment untuk pengujian
#   tanpa root: lihat tests/module_wgtools.t
# #

package ConfigServer::WgTools;

use strict;
use warnings;
use IPC::Open2 ( );
use Socket qw( inet_pton inet_ntop AF_INET );
use ConfigServer::IdTools ( );

our $VERSION = '1.00';

sub wgdir      { $ENV{CSFID_WGDIR}       || '/etc/wireguard' }
sub iface      { $ENV{CSFID_WGIFACE}     || 'wg0' }
sub conf_file  { wgdir( ) . '/' . iface( ) . '.conf' }
sub meta_file  { wgdir( ) . '/csf-wg.meta' }
sub client_dir { wgdir( ) . '/csf-wg-clients' }
sub bin_wg     { $ENV{CSFID_WG}          || '/usr/bin/wg' }
sub bin_wgq    { $ENV{CSFID_WGQUICK}     || '/usr/bin/wg-quick' }
sub bin_sysctl { $ENV{CSFID_SYSTEMCTL}   || '/usr/bin/systemctl' }
sub bin_qr     { $ENV{CSFID_QRENCODE}    || '/usr/bin/qrencode' }
sub unit       { 'wg-quick@' . iface( ) }

use constant PEER_TAG => '# csf-wg peer: ';

# #
#   Validasi
# #

sub valid_name { my ( $n ) = @_; return ( defined $n and $n =~ /\A[A-Za-z0-9][A-Za-z0-9_-]{0,31}\z/ ) ? 1 : 0 }

sub valid_endpoint
{
    my ( $e ) = @_;
    return 0 unless defined $e and length $e <= 253;
    return 1 if $e =~ /\A(?:[A-Za-z0-9](?:[A-Za-z0-9-]*[A-Za-z0-9])?\.)+[A-Za-z]{2,}\z/;     # nama host
    return ConfigServer::IdTools::valid_ip( $e ) ? 1 : 0;
}

# Kunci WireGuard: 32 byte base64 = 44 karakter berakhiran "="
sub valid_key { my ( $k ) = @_; return ( defined $k and $k =~ /\A[A-Za-z0-9+\/]{43}=\z/ ) ? 1 : 0 }

sub is_private_ip
{
    my ( $ip ) = @_;
    return 0 unless defined $ip and $ip =~ /\A(\d+)\.(\d+)\.(\d+)\.(\d+)\z/;
    my ( $a, $b ) = ( $1, $2 );
    return 1 if $a == 10 or $a == 127 or ( $a == 192 and $b == 168 ) or ( $a == 172 and $b >= 16 and $b <= 31 )
             or ( $a == 100 and $b >= 64 and $b <= 127 ) or ( $a == 169 and $b == 254 );
    return 0;
}

# #
#   Aritmetika alamat IPv4 untuk alokasi IP klien
# #

sub ip2n { my ( $ip ) = @_; my $p = inet_pton( AF_INET, $ip ) or return undef; return unpack( 'N', $p ) }
sub n2ip { return inet_ntop( AF_INET, pack( 'N', $_[0] ) ) }

# Kembalikan ( alamat_jaringan, prefix ) dari CIDR IPv4; undef bila tidak cocok untuk VPN.
sub parse_subnet
{
    my ( $cidr ) = @_;
    return ( ) unless defined $cidr and $cidr =~ m{\A(\d+\.\d+\.\d+\.\d+)/(\d{1,2})\z};
    my ( $ip, $pf ) = ( $1, $2 );
    return ( ) unless ConfigServer::IdTools::valid_cidr( $cidr ) == 4;
    return ( ) if $pf < 16 or $pf > 29;                    # minimal beberapa alamat, maksimal 65 ribu
    my $n    = ip2n( $ip ) // return ( );
    my $mask = ( 0xFFFFFFFF << ( 32 - $pf ) ) & 0xFFFFFFFF;
    return ( n2ip( $n & $mask ), $pf );
}

sub server_address
{
    my ( $subnet ) = @_;
    my ( $net, $pf ) = parse_subnet( $subnet ) or return undef;
    return n2ip( ip2n( $net ) + 1 ) . "/$pf";
}

# IP klien berikutnya yang masih bebas: .2, .3, ... sampai sebelum broadcast.
sub next_free_ip
{
    my ( $subnet, @used ) = @_;
    my ( $net, $pf ) = parse_subnet( $subnet ) or return undef;
    my %u = map { ( split m{/}, $_ )[0] => 1 } @used;
    my $base  = ip2n( $net );
    my $count = 2 ** ( 32 - $pf );
    for my $i ( 2 .. $count - 2 )
    {
        my $ip = n2ip( $base + $i );
        return $ip unless $u{$ip};
    }
    return undef;
}

# #
#   Berkas: meta dan konfigurasi server
# #

sub read_meta
{
    my %m;
    for my $l ( ConfigServer::IdTools::slurp_lines( meta_file( ) ) )
    {
        $m{$1} = $2 if $l =~ /\A(\w+)=(.*)\z/;
    }
    return %m;
}

sub write_meta
{
    my ( %m ) = @_;
    ConfigServer::IdTools::write_lines( meta_file( ), map { "$_=$m{$_}" } sort keys %m );
}

# Pecah isi wg0.conf menjadi bagian server dan daftar peer.
# Kembalikan ( \@baris_server, { nama => [baris...] }, [urutan_nama] )
sub parse_conf
{
    my ( @lines ) = @_;
    my ( @server, %peer, @order );
    my $cur;
    for my $l ( @lines )
    {
        if ( $l =~ /\A\Q@{[ PEER_TAG ]}\E([A-Za-z0-9][A-Za-z0-9_-]*)\z/ )
        {
            $cur = $1;
            push @order, $cur unless $peer{$cur};
            $peer{$cur} = [ $l ];
            next;
        }
        if ( defined $cur ) { push @{ $peer{$cur} }, $l } else { push @server, $l }
    }
    return ( \@server, \%peer, \@order );
}

sub peer_field
{
    my ( $lines, $field ) = @_;
    for my $l ( @$lines ) { return $1 if $l =~ /\A\s*\Q$field\E\s*=\s*(.+?)\s*\z/ }
    return undef;
}

sub load_conf
{
    -e conf_file( ) or die "WireGuard belum dipasang. Jalankan: csf-wg install\n";
    return parse_conf( ConfigServer::IdTools::slurp_lines( conf_file( ) ) );
}

sub save_conf
{
    my ( $server, $peer, $order ) = @_;
    my @out = @$server;
    pop @out while @out and $out[-1] eq '';
    for my $n ( @$order )
    {
        next unless $peer->{$n};
        push @out, '', @{ $peer->{$n} };
        pop @out while @out and $out[-1] eq '';
    }
    ConfigServer::IdTools::backup_once( conf_file( ) );
    ConfigServer::IdTools::write_lines( conf_file( ), @out );
}

# #
#   Pemanggilan program luar (selalu bentuk daftar, tanpa shell)
# #

sub run_capture
{
    my ( @cmd ) = @_;
    open( my $fh, '-|', @cmd ) or return undef;
    local $/;
    my $o = <$fh>;
    close $fh;
    return undef if $?;
    return $o;
}

# Jalankan perintah dengan masukan dari stdin (untuk 'wg pubkey').
sub run_stdin
{
    my ( $input, @cmd ) = @_;
    my $pid = IPC::Open2::open2( my $out, my $in, @cmd ) or return undef;
    print $in $input;
    close $in;
    local $/;
    my $o = <$out>;
    close $out;
    waitpid( $pid, 0 );
    return undef if $?;
    return $o;
}

sub chomped { my ( $s ) = @_; return undef unless defined $s; $s =~ s/\s+\z//; return $s }

sub gen_keypair
{
    my $priv = chomped( run_capture( bin_wg( ), 'genkey' ) );
    valid_key( $priv ) or die "wg genkey gagal\n";
    my $pub = chomped( run_stdin( "$priv\n", bin_wg( ), 'pubkey' ) );
    valid_key( $pub ) or die "wg pubkey gagal\n";
    return ( $priv, $pub );
}

sub gen_psk
{
    my $k = chomped( run_capture( bin_wg( ), 'genpsk' ) );
    valid_key( $k ) or die "wg genpsk gagal\n";
    return $k;
}

sub iface_up
{
    open( my $null, '>', '/dev/null' ) or return 0;
    open( my $olderr, '>&', \*STDERR ) or return 0;
    open( STDERR, '>&', $null );
    my $o = run_capture( bin_wg( ), 'show', iface( ) );
    open( STDERR, '>&', $olderr );
    return defined $o ? 1 : 0;
}

# Terapkan perubahan peer ke antarmuka yang sedang jalan tanpa memutus klien lain.
sub apply_live
{
    return 1 unless iface_up( );
    my $stripped = run_capture( bin_wgq( ), 'strip', iface( ) );
    defined $stripped or die "wg-quick strip gagal\n";
    my $tmp = wgdir( ) . '/.csf-wg-sync.' . $$;
    my $old = umask( 0077 );
    open( my $fh, '>', $tmp ) or do { umask( $old ); die "tidak bisa menulis $tmp: $!\n" };
    umask( $old );
    print $fh $stripped;
    close $fh;
    my $rc = system( bin_wg( ), 'syncconf', iface( ), $tmp );
    unlink $tmp;
    $rc == 0 or die "wg syncconf gagal; konfigurasi tersimpan, jalankan 'csf-wg restart'\n";
    return 1;
}

sub systemctl { return system( bin_sysctl( ), @_ ) == 0 ? 1 : 0 }

# Jalankan 'csf ...' sebagai proses anak. Kunci CSF-ID sudah dipegang proses ini; anak yang
# memintanya lagi (csf --vpn memakai take_lock) akan menunggu selamanya (deadlock). Beri tahu
# anak lewat CSFID_NOLOCK bahwa pemanggilnya sudah memegang kunci.
sub run_csf
{
    my ( @args ) = @_;
    local $ENV{CSFID_NOLOCK} = 1;
    return ConfigServer::IdTools::run( ConfigServer::IdTools::bin_csf( ), @args );
}

# #
#   Titik akhir (alamat publik server) untuk file klien
# #

sub detect_source_ip
{
    my $o = run_capture( '/sbin/ip', '-4', 'route', 'get', '1.1.1.1' ) // run_capture( '/usr/sbin/ip', '-4', 'route', 'get', '1.1.1.1' ) // '';
    return $1 if $o =~ /\bsrc\s+(\d+\.\d+\.\d+\.\d+)/;
    return undef;
}

# #
#   Argumen
# #

sub parse_opts
{
    my ( $spec, @args ) = @_;       # $spec: { nama_opsi => 'nilai'|'flag' }
    my ( %o, @pos );
    while ( @args )
    {
        my $a = shift @args;
        if ( $a =~ /\A--([a-z-]+)(?:=(.*))?\z/ and $spec->{$1} )
        {
            my ( $k, $v ) = ( $1, $2 );
            if ( $spec->{$k} eq 'flag' ) { $o{$k} = 1 }
            else
            {
                $v = shift @args unless defined $v;
                die "Opsi --$k membutuhkan nilai\n" unless defined $v;
                $o{$k} = $v;
            }
        }
        elsif ( $a =~ /\A-/ ) { die "Opsi tidak dikenal: $a\n" }
        else { push @pos, $a }
    }
    return ( \%o, @pos );
}

# #
#   Perintah
# #

sub need_root { die "Jalankan sebagai root (sudo).\n" if $> != 0 and !$ENV{CSFID_NOROOT}; }

sub do_install
{
    need_root( );
    ConfigServer::IdTools::take_lock( );
    my ( $o ) = parse_opts( { port => 'v', subnet => 'v', endpoint => 'v', dns => 'v' }, @_ );
    my $port   = $o->{port}   // 51820;
    my $subnet = $o->{subnet} // '10.7.0.0/24';
    my $dns    = $o->{dns}    // '1.1.1.1';
    ConfigServer::IdTools::valid_port( $port ) or die "Port tidak valid: $port\n";
    my ( $net, $pf ) = parse_subnet( $subnet ) or die "Subnet tidak valid (contoh 10.7.0.0/24, prefix 16-29): $subnet\n";
    ConfigServer::IdTools::valid_ip( $dns ) or die "DNS tidak valid: $dns\n";
    die "WireGuard sudah dipasang (" . conf_file( ) . "). Gunakan 'csf-wg add' atau 'csf-wg uninstall --yes' dulu.\n" if -e conf_file( );

    my $endpoint = $o->{endpoint};
    if ( !defined $endpoint )
    {
        $endpoint = detect_source_ip( );
        die "Alamat server tidak terdeteksi. Berikan: csf-wg install --endpoint IP-ATAU-DOMAIN\n" unless $endpoint;
        print "Peringatan: alamat server diambil dari rute lokal ($endpoint), bukan dari internet.\n"
            . "            Jika server di belakang NAT atau ini bukan IP publik, ulangi dengan --endpoint.\n"
            if is_private_ip( $endpoint );
    }
    valid_endpoint( $endpoint ) or die "Endpoint tidak valid: $endpoint\n";

    unless ( -x bin_wg( ) )
    {
        die "wireguard-tools belum terpasang dan pemasangan otomatis dimatikan.\n" if $ENV{CSFID_NOAPT};
        print "Memasang wireguard-tools dan qrencode ...\n";
        local $ENV{DEBIAN_FRONTEND} = 'noninteractive';
        system( '/usr/bin/apt-get', 'install', '-y', 'wireguard-tools', 'qrencode' ) == 0
            or die "apt-get gagal memasang wireguard-tools\n";
        -x bin_wg( ) or die "wg tidak ditemukan setelah pemasangan\n";
    }

    -d wgdir( ) or mkdir( wgdir( ), 0700 ) or die "tidak bisa membuat " . wgdir( ) . ": $!\n";
    chmod 0700, wgdir( );
    my ( $priv, $pub ) = gen_keypair( );
    my $addr = server_address( $subnet );

    my $old = umask( 0077 );
    ConfigServer::IdTools::write_lines( conf_file( ),
        '# Dikelola oleh csf-wg. Peer ditandai "' . PEER_TAG . 'NAMA"; jangan hapus penanda itu.',
        '[Interface]',
        "Address = $addr",
        "ListenPort = $port",
        "PrivateKey = $priv" );
    chmod 0600, conf_file( );
    write_meta( PORT => $port, SUBNET => "$net/$pf", ENDPOINT => $endpoint, DNS => $dns, SERVERPUB => $pub );
    chmod 0600, meta_file( );
    umask( $old );

    # Firewall: port UDP, NAT, forwarding. Dilakukan sebelum antarmuka naik.
    run_csf( '--vpn', 'wireguard', 'on', $port, "$net/$pf" )
        or die "csf --vpn wireguard on gagal; WireGuard belum dijalankan.\n";

    systemctl( 'enable', '--now', unit( ) ) or die "Gagal menjalankan " . unit( ) . " (lihat: systemctl status " . unit( ) . ")\n";
    print "WireGuard terpasang dan berjalan.\n";
    print "  Antarmuka : " . iface( ) . "  ($addr, UDP $port)\n";
    print "  Endpoint  : $endpoint:$port\n";
    print "Tambah pengguna pertama: csf-wg add NAMA\n";
    print "Pastikan 'csf --confirm' sudah dijalankan agar aturan firewall permanen.\n";
    return 1;
}

sub do_service
{
    need_root( );
    my ( $action ) = @_;
    my %ok = map { $_ => 1 } qw( start stop restart );
    if ( $action eq 'status' )
    {
        -e conf_file( ) or die "WireGuard belum dipasang. Jalankan: csf-wg install\n";
        print "Layanan " . unit( ) . ": " . ( system( bin_sysctl( ), 'is-active', '--quiet', unit( ) ) == 0 ? 'AKTIF' : 'mati' ) . "\n";
        system( bin_wg( ), 'show', iface( ) ) if iface_up( );
        return 1;
    }
    $ok{$action} or die "Perintah tidak dikenal: $action\n";
    -e conf_file( ) or die "WireGuard belum dipasang. Jalankan: csf-wg install\n";
    systemctl( $action, unit( ) ) or die "systemctl $action " . unit( ) . " gagal\n";
    print "WireGuard: $action berhasil.\n";
    return 1;
}

sub print_client
{
    my ( $name ) = @_;
    my $f = client_dir( ) . "/$name.conf";
    -e $f or die "Konfigurasi klien tidak ditemukan: $name\n";
    print "\n----- $name.conf (rahasia: berisi kunci privat) -----\n";
    print map { "$_\n" } ConfigServer::IdTools::slurp_lines( $f );
    print "-----\n";
    if ( -x bin_qr( ) and !$ENV{CSFID_NOQR} )
    {
        print "\nKode QR (scan dari aplikasi WireGuard):\n";
        system( bin_qr( ), '-t', 'ansiutf8', '-r', $f );
    }
    else { print "\nUntuk kode QR pasang qrencode: apt install qrencode\n" }
    print "File: $f\n";
}

sub do_add
{
    need_root( );
    ConfigServer::IdTools::take_lock( );
    my ( $o, $name ) = parse_opts( { split => 'flag' }, @_ );
    valid_name( $name ) or die "Nama tidak valid (huruf/angka/_/-, maksimal 32, mulai huruf/angka): " . ( $name // '' ) . "\n";
    my ( $server, $peer, $order ) = load_conf( );
    die "Pengguna '$name' sudah ada. Hapus dulu: csf-wg del $name\n" if $peer->{$name};
    my %m = read_meta( );
    for my $k ( qw( PORT SUBNET ENDPOINT DNS SERVERPUB ) ) { defined $m{$k} or die "Metadata server rusak ($k hilang). Pasang ulang dengan csf-wg install.\n" }

    my @used = ( ( map { ( split m{/}, $_ )[0] } grep { defined } peer_field( $server, 'Address' ) ),
                 ( map { peer_field( $peer->{$_}, 'AllowedIPs' ) // () } @$order ) );
    my $ip = next_free_ip( $m{SUBNET}, @used ) or die "Subnet $m{SUBNET} penuh.\n";

    my ( $cpriv, $cpub ) = gen_keypair( );
    my $psk = gen_psk( );

    $peer->{$name} = [
        PEER_TAG . $name,
        '[Peer]',
        "PublicKey = $cpub",
        "PresharedKey = $psk",
        "AllowedIPs = $ip/32",
    ];
    push @$order, $name;

    my $allowed = $o->{split} ? $m{SUBNET} : '0.0.0.0/0, ::/0';
    my $cdir = client_dir( );
    my $old = umask( 0077 );
    -d $cdir or mkdir( $cdir, 0700 ) or do { umask( $old ); die "tidak bisa membuat $cdir: $!\n" };
    my $cf = "$cdir/$name.conf";
    ConfigServer::IdTools::write_lines( $cf,
        '[Interface]',
        "PrivateKey = $cpriv",
        "Address = $ip/32",
        "DNS = $m{DNS}",
        '',
        '[Peer]',
        "PublicKey = $m{SERVERPUB}",
        "PresharedKey = $psk",
        "Endpoint = $m{ENDPOINT}:$m{PORT}",
        "AllowedIPs = $allowed",
        'PersistentKeepalive = 25' );
    chmod 0600, $cf;
    umask( $old );

    save_conf( $server, $peer, $order );
    apply_live( );
    print "Pengguna '$name' ditambahkan ($ip).\n";
    print "Mode split tunnel: hanya lalu lintas ke $m{SUBNET} lewat VPN.\n" if $o->{split};
    print_client( $name );
    return 1;
}

sub do_del
{
    need_root( );
    ConfigServer::IdTools::take_lock( );
    my ( $o, $name ) = parse_opts( { }, @_ );
    valid_name( $name ) or die "Nama tidak valid: " . ( $name // '' ) . "\n";
    my ( $server, $peer, $order ) = load_conf( );
    $peer->{$name} or die "Pengguna '$name' tidak ditemukan.\n";
    delete $peer->{$name};
    @$order = grep { $_ ne $name } @$order;
    save_conf( $server, $peer, $order );
    apply_live( );
    unlink client_dir( ) . "/$name.conf";
    print "Pengguna '$name' dihapus dan aksesnya dicabut.\n";
    return 1;
}

sub do_list
{
    my ( $server, $peer, $order ) = load_conf( );
    my %hs;
    if ( iface_up( ) )
    {
        my $o = run_capture( bin_wg( ), 'show', iface( ), 'latest-handshakes' ) // '';
        for my $l ( split /\n/, $o ) { $hs{$1} = $2 if $l =~ /\A(\S+)\s+(\d+)\z/ }
    }
    if ( !@$order ) { print "Belum ada pengguna. Tambah: csf-wg add NAMA\n"; return 1 }
    printf "%-20s %-18s %s\n", 'NAMA', 'IP', 'HANDSHAKE TERAKHIR';
    for my $n ( @$order )
    {
        my $pub = peer_field( $peer->{$n}, 'PublicKey' ) // '';
        my $t   = $hs{$pub};
        my $when = !%hs ? '-' : ( $t ? scalar( localtime $t ) : 'belum pernah' );
        printf "%-20s %-18s %s\n", $n, ( peer_field( $peer->{$n}, 'AllowedIPs' ) // '?' ), $when;
    }
    return 1;
}

sub do_show
{
    need_root( );
    my ( $o, $name ) = parse_opts( { }, @_ );
    valid_name( $name ) or die "Nama tidak valid: " . ( $name // '' ) . "\n";
    print_client( $name );
    return 1;
}

sub do_uninstall
{
    need_root( );
    ConfigServer::IdTools::take_lock( );
    my ( $o ) = parse_opts( { yes => 'flag' }, @_ );
    -e conf_file( ) or die "WireGuard belum dipasang.\n";
    die "Ini menghapus server WireGuard dan SEMUA pengguna (cadangan dibuat). Ulangi dengan: csf-wg uninstall --yes\n" unless $o->{yes};

    my $bk = ( $ENV{CSFID_BACKUPDIR} // '/root' ) . '/wireguard-backup-' . time( ) . '.tar.gz';
    my $old = umask( 0077 );
    my $ok = system( 'tar', '-czf', $bk, '-C', '/', substr( wgdir( ), 1 ) ) == 0;
    umask( $old );
    $ok or die "Gagal membuat cadangan; tidak ada yang dihapus.\n";

    systemctl( 'disable', '--now', unit( ) );
    run_csf( '--vpn', 'wireguard', 'off' )
        or print STDERR "Peringatan: csf --vpn wireguard off gagal\n";
    unlink conf_file( ), meta_file( );
    for my $f ( glob( client_dir( ) . '/*.conf' ) ) { unlink $f }
    rmdir client_dir( );
    print "Server WireGuard dihapus. Cadangan: $bk\n";
    print "Paket wireguard-tools tidak dihapus.\n";
    return 1;
}

# #
#   Titik masuk
# #

sub usage
{
    return <<'EOT';
csf-wg: kelola server WireGuard di samping CSF

  csf-wg install [--port 51820] [--subnet 10.7.0.0/24] [--endpoint IP|DOMAIN] [--dns 1.1.1.1]
  csf-wg start | stop | restart | status
  csf-wg add NAMA [--split]     tambah pengguna, tampilkan konfigurasi dan kode QR
  csf-wg del NAMA               hapus pengguna dan cabut aksesnya
  csf-wg list                   daftar pengguna dan handshake terakhir
  csf-wg show NAMA              tampilkan lagi konfigurasi pengguna
  csf-wg uninstall --yes        hapus server WireGuard (dengan cadangan)
EOT
}

sub main
{
    my ( $cmd, @args ) = @_;
    my %act = (
        install   => \&do_install,
        add       => \&do_add,
        del       => \&do_del,
        list      => \&do_list,
        show      => \&do_show,
        uninstall => \&do_uninstall,
    );
    my $rc = eval {
        if ( !defined $cmd or $cmd =~ /\A(?:-h|--help|help)\z/ ) { print usage( ); return 1 }
        if ( $cmd =~ /\A(?:start|stop|restart|status)\z/ ) { return do_service( $cmd ) }
        my $f = $act{$cmd} or die "Perintah tidak dikenal: $cmd\n\n" . usage( );
        return $f->( @args );
    };
    if ( !$rc ) { my $e = $@ || "gagal\n"; print STDERR "csf-wg: $e"; return 1 }
    return 0;
}

1;
