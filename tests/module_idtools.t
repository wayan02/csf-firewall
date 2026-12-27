#!/usr/bin/env perl
# #
#   Uji ConfigServer::IdTools (tambahan CSF-ID)
#
#   Jalankan dari root repo:
#       prove -I src tests/module_idtools.t
#
#   Tidak memerlukan root dan tidak menyentuh /etc. Semua file memakai
#   direktori sementara lewat variabel lingkungan CSFID_*.
# #

use strict;
use warnings;
use Test::More;
use File::Temp qw( tempdir );

use_ok( 'ConfigServer::IdTools' );

my $d = tempdir( CLEANUP => 1 );
$ENV{CSFID_NOBACKUP} = 1;
$ENV{CSFID_CONF}  = "$d/csf.conf";
$ENV{CSFID_ALLOW} = "$d/csf.allow";
$ENV{CSFID_STATE} = $d;
$ENV{CSFID_SSHD}  = "$d/sshd_config";
$ENV{CSFID_POST}  = "$d/csfpost.sh";
$ENV{CSFID_SYSCTL} = "$d/sysctl.conf";
$ENV{CSFID_NOSYSCTL} = 1;
$ENV{CSFID_NOEXT} = 1;
$ENV{CSFID_NOLOCK} = 1;
$ENV{CSFID_CSF}   = '/bin/true';            # csf -r palsu

sub put { my ( $f, $t ) = @_; open my $fh, '>', $f or die; print $fh $t; close $fh }
sub get { my ( $f ) = @_; open my $fh, '<', $f or return ''; local $/; my $t = <$fh>; close $fh; return $t }

# --- validasi --------------------------------------------------------
is( ConfigServer::IdTools::valid_ip( '1.2.3.4' ), 4, 'ipv4' );
is( ConfigServer::IdTools::valid_ip( '2001:db8::1' ), 6, 'ipv6' );
is( ConfigServer::IdTools::valid_ip( '999.1.1.1' ), 0, 'ipv4 salah' );
is( ConfigServer::IdTools::valid_ip( '1.2.3.4; rm -rf /' ), 0, 'injeksi ditolak' );
is( ConfigServer::IdTools::valid_ip( '' ), 0, 'kosong' );
is( ConfigServer::IdTools::valid_cidr( '173.245.48.0/20' ), 4, 'cidr4' );
is( ConfigServer::IdTools::valid_cidr( '2400:cb00::/32' ), 6, 'cidr6' );
is( ConfigServer::IdTools::valid_cidr( '1.2.3.0/33' ), 0, 'prefix4 terlalu besar' );
is( ConfigServer::IdTools::valid_cidr( '::/129' ), 0, 'prefix6 terlalu besar' );
ok( ConfigServer::IdTools::valid_port( 22 ), 'port 22' );
ok( !ConfigServer::IdTools::valid_port( 0 ), 'port 0' );
ok( !ConfigServer::IdTools::valid_port( 65536 ), 'port 65536' );
ok( !ConfigServer::IdTools::valid_port( '22,80' ), 'port koma' );

# --- durasi ----------------------------------------------------------
is( ConfigServer::IdTools::parse_duration( undef ), 3600, 'default 1 jam' );
is( ConfigServer::IdTools::parse_duration( '30m' ), 1800, '30m' );
is( ConfigServer::IdTools::parse_duration( '2h' ), 7200, '2h' );
is( ConfigServer::IdTools::parse_duration( '1d' ), 86400, '1d' );
is( ConfigServer::IdTools::parse_duration( '3600' ), 3600, 'detik' );
is( ConfigServer::IdTools::parse_duration( '5s' ), undef, 'terlalu pendek' );
is( ConfigServer::IdTools::parse_duration( '99d' ), undef, 'terlalu panjang' );
is( ConfigServer::IdTools::parse_duration( 'abc' ), undef, 'bukan angka' );

# --- daftar port -----------------------------------------------------
is( ConfigServer::IdTools::list_add( '22,80', 443, 22 ), '22,80,443', 'add tanpa duplikat' );
is( ConfigServer::IdTools::list_add( '22,80', 2222 ), '22,80,2222', 'add urut numerik' );
is( ConfigServer::IdTools::list_del( '22,80,443', 80, 443 ), '22', 'del' );
ok( ConfigServer::IdTools::list_has( '22,80', 80 ), 'has' );
ok( !ConfigServer::IdTools::list_has( '22,8080', 80 ), 'has tidak cocok sebagian' );

# --- csf.conf --------------------------------------------------------
put( "$d/csf.conf", qq{# TCP_IN = "999"\nTESTING = "1"\nTCP_IN = "22,80,443"  # komentar\nUI = "0"\n} );
is( ConfigServer::IdTools::conf_get( 'TCP_IN' ), '22,80,443', 'conf_get abaikan komentar' );
ConfigServer::IdTools::conf_set( 'TCP_IN', '22,80' );
like( get( "$d/csf.conf" ), qr/^TCP_IN = "22,80"  # komentar$/m, 'conf_set mempertahankan komentar akhir' );
like( get( "$d/csf.conf" ), qr/^# TCP_IN = "999"$/m, 'baris komentar tidak disentuh' );
eval { ConfigServer::IdTools::conf_set( 'NOPE', '1' ) };
like( $@, qr/tidak ditemukan/, 'kunci tak ada = error' );
eval { ConfigServer::IdTools::conf_set( 'UI', qq{1"\nEVIL = "1} ) };
like( $@, qr/tidak valid/, 'injeksi nilai ditolak' );

# --- cadangan: satu kali per proses, berisi keadaan awal ---------------
{
    local $ENV{CSFID_NOBACKUP};
    my $f = "$d/bk.conf";
    put( $f, qq{A = "1"\nB = "1"\n} );
    chmod 0600, $f;
    ConfigServer::IdTools::conf_set( 'A', '2', $f );
    ConfigServer::IdTools::conf_set( 'B', '2', $f );
    is( sprintf( '%04o', ( stat "$f.bak-idtools" )[2] & 07777 ), '0600', 'cadangan mewarisi mode 0600 (tidak terbuka)' );
    like( get( "$f.bak-idtools" ), qr/A = "1"/, 'cadangan berisi keadaan sebelum perubahan pertama' );
    unlike( get( "$f.bak-idtools" ), qr/"2"/, 'cadangan tidak tertimpa perubahan berikutnya' );
}

# --- sshd ------------------------------------------------------------
put( "$d/sshd_config", "#Port 22\n" );
is_deeply( [ ConfigServer::IdTools::sshd_ports( ) ], [ 22 ], 'default 22' );
put( "$d/sshd_config", "Port 2222\n  Port 2200 # catatan\nPort abc\nMatch User x\n  Port 9999\n" );
is_deeply( [ ConfigServer::IdTools::sshd_ports( ) ], [ 2222, 2200 ], 'beberapa Port, berhenti di Match' );
put( "$d/extra.conf", "Port 3333\n" );
put( "$d/sshd_config", "Include $d/extra.conf\nPort 2222\n" );
is_deeply( [ ConfigServer::IdTools::sshd_ports( ) ], [ 3333, 2222 ], 'Include diikuti' );

# --- ss / ssh.socket -------------------------------------------------
my $ss = qq{LISTEN 0 128 0.0.0.0:2222 0.0.0.0:* users:(("sshd",pid=1,fd=3))\nLISTEN 0 128 [::]:2222 [::]:* users:(("sshd",pid=1,fd=4))\nLISTEN 0 511 0.0.0.0:80 0.0.0.0:* users:(("nginx",pid=2,fd=5))\n};
is_deeply( [ ConfigServer::IdTools::parse_ss_ports( $ss ) ], [ 2222, 2222 ], 'ss: hanya sshd, bukan nginx' );
is_deeply( [ ConfigServer::IdTools::parse_socket_listen( "Listen=[::]:2200 (Stream)\nListen=0.0.0.0:2200 (Stream)\n" ) ], [ 2200, 2200 ], 'ssh.socket Listen' );

# --- sshsync ---------------------------------------------------------
put( "$d/csf.conf", qq{TCP_IN = "22,80"\nTCP6_IN = "22,80"\n} );
put( "$d/sshd_config", "Port 2222\n" );
{ local *STDOUT; open STDOUT, '>', '/dev/null'; ConfigServer::IdTools::do_sshsync( 0 ); }
is( ConfigServer::IdTools::conf_get( 'TCP_IN' ), '22,80,2222', 'sshsync menambah port baru, port 22 tetap' );
is( ConfigServer::IdTools::conf_get( 'TCP6_IN' ), '22,80,2222', 'sshsync TCP6_IN' );
{ local *STDOUT; open STDOUT, '>', '/dev/null'; ConfigServer::IdTools::do_sshsync( 0 ); }
is( ConfigServer::IdTools::conf_get( 'TCP_IN' ), '22,80,2222', 'sshsync idempoten' );
put( "$d/sshd_config", "Port 3000\n" );
{ local *STDOUT; open STDOUT, '>', '/dev/null'; ConfigServer::IdTools::do_sshsync( 0 ); }
is( ConfigServer::IdTools::conf_get( 'TCP_IN' ), '22,80,2222,3000', 'tanpa --prune port lama tidak dihapus' );
{ local *STDOUT; open STDOUT, '>', '/dev/null'; ConfigServer::IdTools::do_sshsync( 1 ); }
is( ConfigServer::IdTools::conf_get( 'TCP_IN' ), '80,3000', '--prune menutup port SSH lama termasuk 22 bila port baru terdeteksi' ) or diag( ConfigServer::IdTools::conf_get( 'TCP_IN' ) );

# tebakan 22 (tidak ada sumber) tidak boleh ditutup oleh --prune
put( "$d/csf.conf", qq{TCP_IN = "22,80"\nTCP6_IN = "22,80"\n} );
put( "$d/sshd_config", "# kosong\n" );
{ local *STDOUT; open STDOUT, '>', '/dev/null'; ConfigServer::IdTools::do_sshsync( 1 ); }
is( ConfigServer::IdTools::conf_get( 'TCP_IN' ), '22,80', '--prune tidak menutup 22 bila deteksi hanya tebakan' );
{ no warnings 'once'; ok( $ConfigServer::IdTools::PORTS_FALLBACK, 'penanda fallback aktif' ); }

# --- Cloudflare ------------------------------------------------------
my $v4 = join "\n", qw( 173.245.48.0/20 103.21.244.0/22 103.22.200.0/22 103.31.4.0/22 141.101.64.0/18 );
my $v6 = join "\n", qw( 2400:cb00::/32 2606:4700::/32 2803:f800::/32 2405:b500::/32 2405:8100::/32 );
my @l4 = ConfigServer::IdTools::parse_cf_list( $v4, 4 );
is( scalar @l4, 5, 'parse v4' );
my @l6 = ConfigServer::IdTools::parse_cf_list( $v6, 6 );
is( scalar @l6, 5, 'parse v6' );
my @r = ConfigServer::IdTools::parse_cf_list( "$v4\n<html>error</html>", 4 );
is( scalar @r, 0, 'satu baris buruk menolak seluruh daftar' );
@r = ConfigServer::IdTools::parse_cf_list( "$v4\n1.2.3.4", 4 );
is( scalar @r, 0, 'IP tanpa prefix ditolak' );
@r = ConfigServer::IdTools::parse_cf_list( $v6, 4 );
is( scalar @r, 0, 'v6 ditolak sebagai v4' );

put( "$d/csf.conf", qq{TCP_IN = "22,80,443"\nTCP6_IN = "22,80,443"\nUDP_IN = "53,443"\nUDP6_IN = "53"\nIPV6 = "1"\n} );
put( "$d/csf.allow", "1.1.1.1\n" );
ConfigServer::IdTools::cf_save_cache( { 4 => \@l4, 6 => \@l6 } );
{
    no warnings 'redefine';
    local *ConfigServer::IdTools::cf_fetch = sub { { 4 => \@l4, 6 => \@l6 } };
    local *STDOUT; open STDOUT, '>', '/dev/null';
    ConfigServer::IdTools::do_cfonly( 'on' );
}
is( ConfigServer::IdTools::conf_get( 'TCP_IN' ), '22', 'cfonly on: 80/443 dihapus dari TCP_IN' );
is( ConfigServer::IdTools::conf_get( 'UDP_IN' ), '53', 'cfonly on: 443/udp juga dihapus' );
my $allow = get( "$d/csf.allow" );
like( $allow, qr/^1\.1\.1\.1$/m, 'entri lama csf.allow dipertahankan' );
like( $allow, qr/^tcp\|in\|d=443\|s=173\.245\.48\.0\/20$/m, 'aturan 443 per CIDR' );
like( $allow, qr/^tcp\|in\|d=80\|s=2400:cb00::\/32$/m, 'aturan v6 ditulis saat IPV6=1' );
ok( ConfigServer::IdTools::cf_status( ), 'status aktif' );
{ local *STDOUT; open STDOUT, '>', '/dev/null'; ConfigServer::IdTools::do_cfonly( 'off' ); }
is( ConfigServer::IdTools::conf_get( 'TCP_IN' ), '22,80,443', 'cfonly off: 80/443 kembali' );
is( ConfigServer::IdTools::conf_get( 'UDP_IN' ), '53,443', 'cfonly off: UDP kembali sesuai asal' );
is( ConfigServer::IdTools::conf_get( 'UDP6_IN' ), '53', 'cfonly off: UDP6 tidak mendapat 443 yang tidak ada dahulu' );
unlike( get( "$d/csf.allow" ), qr/csf-cfonly|173\.245/, 'blok CF dibersihkan' );
like( get( "$d/csf.allow" ), qr/^1\.1\.1\.1$/m, 'entri lama masih ada setelah off' );

# gagal unduh + tanpa cache = tidak mengubah apa pun
unlink "$d/cloudflare-ips.cache";
put( "$d/csf.conf", qq{TCP_IN = "22,80,443"\nIPV6 = "0"\n} );
{
    no warnings 'redefine';
    local *ConfigServer::IdTools::cf_fetch = sub { undef };
    eval { local *STDOUT; open STDOUT, '>', '/dev/null'; ConfigServer::IdTools::do_cfonly( 'on' ) };
    like( $@, qr/Gagal mengunduh/, 'unduhan gagal tanpa cache = error' );
}
is( ConfigServer::IdTools::conf_get( 'TCP_IN' ), '22,80,443', 'konfigurasi tidak berubah saat gagal' );

# --- VPN -------------------------------------------------------------
put( "$d/csf.conf", qq{UDP_IN = "53"\nUDP6_IN = "53"\n} );
{ local *STDOUT; open STDOUT, '>', '/dev/null'; ConfigServer::IdTools::do_vpn( 'wireguard', 'on' ); }
is( ConfigServer::IdTools::conf_get( 'UDP_IN' ), '53,51820', 'wireguard membuka 51820/udp' );
my $post = get( "$d/csfpost.sh" );
like( $post, qr/-i wg\+ -j ACCEPT/, 'aturan INPUT wg+' );
like( $post, qr/MASQUERADE/, 'NAT' );
{ local *STDOUT; open STDOUT, '>', '/dev/null'; ConfigServer::IdTools::do_vpn( 'wireguard', 'on' ); }
my $n = () = get( "$d/csfpost.sh" ) =~ /BEGIN csf-vpn-wireguard/g;
is( $n, 1, 'on dua kali tidak menggandakan blok' );
{ local *STDOUT; open STDOUT, '>', '/dev/null'; ConfigServer::IdTools::do_vpn( 'wireguard', 'off' ); }
unlike( get( "$d/csfpost.sh" ), qr/wg\+/, 'off menghapus blok' );
is( ConfigServer::IdTools::conf_get( 'UDP_IN' ), '53', 'off menutup port' );
eval { ConfigServer::IdTools::do_vpn( 'openvpn', 'on', '99999' ) };
like( $@, qr/Port tidak valid/, 'port VPN salah ditolak' );
eval { ConfigServer::IdTools::do_vpn( 'openvpn', 'on', '1194', '10.8.0.0;reboot' ) };
ok( $@, 'subnet berbahaya ditolak' );

# --- validasi ketat (baris baru di akhir tidak boleh lolos) ----------
ok( !ConfigServer::IdTools::valid_port( "22\n" ), 'port dengan newline ditolak' );
is( ConfigServer::IdTools::valid_ip( "1.2.3.4\n" ), 0, 'ip dengan newline ditolak' );
is( ConfigServer::IdTools::valid_cidr( "1.2.3.0/24\n" ), 0, 'cidr dengan newline ditolak' );
is( ConfigServer::IdTools::parse_duration( "1h\n" ), undef, 'durasi dengan newline ditolak' );

# --- restart gagal harus terlihat -------------------------------------
{
    local $ENV{CSFID_CSF} = '/bin/false';
    put( "$d/csf.conf", qq{TESTING = "1"\nTCP_IN = "22"\nTCP6_IN = "22"\n} );
    eval { local *STDOUT; open STDOUT, '>', '/dev/null'; ConfigServer::IdTools::do_confirm( ) };
    like( $@, qr/csf -r gagal/, 'confirm: restart gagal = error' );
    is( ConfigServer::IdTools::conf_get( 'TESTING' ), '1', 'confirm: TESTING dikembalikan ke 1 bila restart gagal' );

    put( "$d/sshd_config", "Port 2200\n" );
    eval { local *STDOUT; open STDOUT, '>', '/dev/null'; ConfigServer::IdTools::do_sshsync( 0 ) };
    like( $@, qr/csf -r gagal/, 'sshsync: restart gagal = error (exit status gagal)' );
}

# --- VPN: aturan idempoten, IPv6 forwarding tidak disentuh --------------
put( "$d/csf.conf", qq{UDP_IN = "53"\nUDP6_IN = "53"\n} );
unlink "$d/csfpost.sh";
{ local *STDOUT; open STDOUT, '>', '/dev/null'; ConfigServer::IdTools::do_vpn( 'openvpn', 'on' ); }
my $vp = get( "$d/csfpost.sh" );
like( $vp, qr/iptables -w -C INPUT -i tun\+ -j ACCEPT 2>\/dev\/null \|\| iptables -w -I INPUT 1/, 'aturan dicek -C sebelum ditambah' );
like( $vp, qr/-t nat -C POSTROUTING/, 'NAT dicek -C' );
unlike( get( "$d/sysctl.conf" ), qr/ipv6/, 'forwarding IPv6 tidak dinyalakan' );
like( get( "$d/sysctl.conf" ), qr/net\.ipv4\.ip_forward = 1/, 'forwarding IPv4 dinyalakan' );
is( system( 'bash', '-n', "$d/csfpost.sh" ), 0, 'csfpost.sh hasil generate lolos bash -n' );


# --- UI: port aman, kredensial tampil saat on dan status ------------------
{
    ok( ConfigServer::IdTools::unsafe_port( 6666 ), '6666 dikenali sebagai port yang diblokir peramban' );
    ok( ConfigServer::IdTools::unsafe_port( 6669 ), '6669 diblokir' );
    ok( !ConfigServer::IdTools::unsafe_port( 8666 ), '8666 aman' );
    ok( !ConfigServer::IdTools::unsafe_port( 8443 ), '8443 aman' );

    my $u = tempdir( CLEANUP => 1 );
    put( "$u/ssl.sh", "#!/bin/sh\nwhile [ \$# -gt 0 ]; do case \"\$1\" in -keyout) k=\$2;; -out) c=\$2;; esac; shift; done\necho k > \"\$k\"; echo c > \"\$c\"\n", 0755 );
    put( "$u/systemctl", "#!/bin/sh\nexit 0\n" );
    chmod 0755, "$u/ssl.sh", "$u/systemctl";
    put( "$u/csf.conf", qq{UI = "0"\nUI_PORT = "6666"\nUI_USER = ""\nUI_PASS = ""\nTCP_IN = "22,80,8666"\nTCP6_IN = "22"\nTESTING = "0"\n} );
    local $ENV{CSFID_CONF}      = "$u/csf.conf";
    local $ENV{CSFID_UIDIR}     = "$u/ui";
    local $ENV{CSFID_OPENSSL}   = "$u/ssl.sh";
    local $ENV{CSFID_SYSTEMCTL} = "$u/systemctl";
    put( "$u/csf", "#!/bin/sh\necho RESTART-OUTPUT-PANJANG\n" );
    chmod 0755, "$u/csf";
    local $ENV{CSFID_CSF}       = "$u/csf";
    local $ENV{CSFID_SERVERIP}  = '203.0.113.9';
    local $ENV{SSH_CLIENT}      = '198.51.100.4 51000 22';
    local $ENV{CSFID_NOLOCK}    = 1;

    sub ui_run
    {
        my ( @a ) = @_;
        my $f = "$u/out.txt";
        open( my $save, '>&', \*STDOUT );
        open( STDOUT, '>', $f ) or die;
        my $r = eval { ConfigServer::IdTools::do_ui( @a ) };
        my $e = $@;
        close STDOUT; open( STDOUT, '>&', $save );
        return ( get( $f ), $e );
    }

    my ( $o, $e ) = ui_run( 'status' );
    like( $o, qr/nonaktif/, 'status: UI mati' );

    ( $o, $e ) = ui_run( 'on' );
    is( $e, '', 'ui on tanpa galat' ) or diag( $e );
    is( ConfigServer::IdTools::conf_get( 'UI_PORT' ), '8666', 'port yang diblokir peramban dipindah ke 8666' );
    like( $o, qr/dipindahkan ke 8666/, 'pengguna diberi tahu port dipindah' );
    like( $o, qr{URL\s+: https://203\.0\.113\.9:8666/}, 'URL lengkap ditampilkan' );
    like( $o, qr/Pengguna : csfadmin/, 'pengguna ditampilkan' );
    my $pw = ConfigServer::IdTools::conf_get( 'UI_PASS' );
    is( length $pw, 24, 'password acak 24 karakter tersimpan' );
    like( $o, qr/Password : \Q$pw\E/, 'password ditampilkan saat on' );
    ok( index( $o, 'RESTART-OUTPUT-PANJANG' ) < index( $o, 'Password :' ), 'informasi login dicetak SETELAH keluaran csf -r (tidak terdorong keluar layar)' );
    like( $o, qr/\A.*?=== UI CSF siap ===.*\z/s, 'penanda akhir tampil' );
    my $tail = substr( $o, rindex( $o, '=== UI CSF siap' ) );
    like( $tail, qr/URL.*Pengguna.*Password.*csf --uiallow.*csf --ui status/s, 'blok terakhir memuat URL, pengguna, password, dan langkah izin IP' );
    like( $o, qr/csf --uiallow 198\.51\.100\.4 1h/, 'contoh uiallow memakai IP klien SSH' );
    unlike( ConfigServer::IdTools::conf_get( 'TCP_IN' ), qr/8666/, 'port UI dikeluarkan dari TCP_IN' );

    ( $o, $e ) = ui_run( 'status' );
    like( $o, qr/AKTIF di port 8666/, 'status: aktif' );
    like( $o, qr{https://203\.0\.113\.9:8666/}, 'status menampilkan URL' );
    like( $o, qr/Password : \Q$pw\E/, 'status menampilkan password' );
    unlike( $o, qr/PERINGATAN: port/, 'tidak ada peringatan port' );

    ConfigServer::IdTools::conf_set( 'UI_PORT', '6666' );
    ( $o, $e ) = ui_run( 'status' );
    like( $o, qr/ERR_UNSAFE_PORT/, 'status memperingatkan port yang diblokir peramban' );

    ( $o, $e ) = ui_run( 'off' );
    ok( ConfigServer::IdTools::conf_get( 'UI_PASS' ) ne $pw, 'off mengacak password' );
    ( $o, $e ) = ui_run( 'status' );
    like( $o, qr/nonaktif/, 'status setelah off' );
    unlike( $o, qr/Password/, 'status nonaktif tidak menampilkan password' );
}


# --- UI: daftar izin tingkat LFD (ui.allow) -------------------------------
{
    my $u = tempdir( CLEANUP => 1 );
    mkdir "$u/ui";
    put( "$u/csf.conf", qq{UI = "1"\nUI_PORT = "8666"\nUI_ALLOW = "1"\n} );
    local $ENV{CSFID_CONF}   = "$u/csf.conf";
    local $ENV{CSFID_UIDIR}  = "$u/ui";
    local $ENV{CSFID_CSF}    = '/bin/true';
    local $ENV{CSFID_NOLOCK} = 1;
    my $f = "$u/ui/ui.allow";

    sub quiet { my ( $c ) = @_; open( my $s, '>&', \*STDOUT ); open( STDOUT, '>', '/dev/null' ); my $r = eval { $c->( ) }; my $e = $@; close STDOUT; open( STDOUT, '>&', $s ); return $e }

    is( quiet( sub { ConfigServer::IdTools::do_uiallow( '203.0.113.5', '1h' ) } ), '', 'uiallow tanpa galat' );
    like( get( $f ), qr/\A203\.0\.113\.5 # csf-id exp=\d+\n\z/, 'IP dicatat di ui.allow (daftar izin LFD)' );
    my ( $exp ) = get( $f ) =~ /exp=(\d+)/;
    ok( $exp > time( ) + 3500 && $exp <= time( ) + 3601, 'kedaluwarsa sesuai durasi' );

    # LFD memakai kolom pertama sebagai IP; komentar sesudahnya diabaikan
    my ( $first ) = split /\s/, ( split /\n/, get( $f ) )[0];
    is( $first, '203.0.113.5', 'format terbaca oleh parser LFD' );

    quiet( sub { ConfigServer::IdTools::do_uiallow( '203.0.113.5', '2h' ) } );
    is( scalar( () = get( $f ) =~ /^203\.0\.113\.5 /mg ), 1, 'izin ulang tidak menggandakan entri' );

    put( $f, "# dibuat admin\n198.51.100.0/24\n198.51.100.9 # manual\n" . get( $f ) );
    quiet( sub { ConfigServer::IdTools::do_uiallow( '198.51.100.9', '1h' ) } );
    unlike( get( $f ), qr/198\.51\.100\.9 # csf-id/, 'entri manual admin tidak ditimpa' );
    like( get( $f ), qr/^198\.51\.100\.0\/24$/m, 'baris admin lain utuh' );
    like( get( $f ), qr/^# dibuat admin$/m, 'komentar admin utuh' );

    quiet( sub { ConfigServer::IdTools::do_uideny( '203.0.113.5' ) } );
    unlike( get( $f ), qr/203\.0\.113\.5/, 'uideny menghapus entri dari ui.allow' );
    like( get( $f ), qr/198\.51\.100\.9 # manual/, 'uideny tidak menyentuh entri manual' );

    # entri kedaluwarsa dibersihkan
    my @l = ConfigServer::IdTools::ui_allow_clean( 2000, undef, '192.0.2.1 # csf-id exp=1000', '192.0.2.2 # csf-id exp=3000', '192.0.2.3' );
    is_deeply( \@l, [ '192.0.2.2 # csf-id exp=3000', '192.0.2.3' ], 'entri kedaluwarsa dibuang, lainnya tetap' );

    # UI_ALLOW=0: tidak menulis ui.allow
    put( "$u/csf.conf", qq{UI = "1"\nUI_PORT = "8666"\nUI_ALLOW = "0"\n} );
    unlink $f;
    quiet( sub { ConfigServer::IdTools::do_uiallow( '203.0.113.7', '1h' ) } );
    ok( !-e $f, 'UI_ALLOW=0: ui.allow tidak dibuat' );
}

# --- password acak ---------------------------------------------------
my $p1 = ConfigServer::IdTools::random_password( 24 );
my $p2 = ConfigServer::IdTools::random_password( 24 );
like( $p1, qr/^[A-Za-z0-9]{24}$/, 'password 24 karakter alfanumerik' );
isnt( $p1, $p2, 'password acak berbeda' );

done_testing( );
