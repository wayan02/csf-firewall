#!/usr/bin/perl
# Uji ConfigServer::WgTools tanpa root dan tanpa WireGuard sungguhan:
# wg, wg-quick, systemctl, qrencode, dan csf diganti skrip palsu.
use strict;
use warnings;
use Test::More;
use File::Temp qw( tempdir );
use lib 'src';

my $d = tempdir( CLEANUP => 1 );
mkdir "$d/bin"; mkdir "$d/wg"; mkdir "$d/state";

sub put { my ( $f, $c, $m ) = @_; open my $o, '>', $f or die; print $o $c; close $o; chmod( $m // 0644, $f ) }
sub get { my ( $f ) = @_; open my $i, '<', $f or return ''; local $/; my $c = <$i>; close $i; return $c }

put( "$d/bin/wg", <<'SH', 0755 );
#!/bin/sh
echo "wg $*" >> "$FAKE/log"
case "$1" in
  genkey) head -c 32 /dev/urandom | base64 | tr '+/' 'ab' ;;
  genpsk) head -c 32 /dev/urandom | base64 | tr '+/' 'cd' ;;
  pubkey) read k; echo "$k" | tr 'a-m' 'n-z' ;;
  show)   [ -e "$FAKE/up" ] || exit 1; [ "$3" = latest-handshakes ] && cat "$FAKE/handshakes" 2>/dev/null; exit 0 ;;
  syncconf) cp "$3" "$FAKE/synced"; exit 0 ;;
esac
SH
put( "$d/bin/wg-quick", "#!/bin/sh\n[ \"\$1\" = strip ] && grep -v '^Address' \"\$CSFID_WGDIR/wg0.conf\"\n", 0755 );
put( "$d/bin/systemctl", <<'SH', 0755 );
#!/bin/sh
echo "systemctl $*" >> "$FAKE/log"
case "$1" in
  enable|start|restart) touch "$FAKE/up" ;;
  disable|stop) rm -f "$FAKE/up" ;;
  is-active) [ -e "$FAKE/up" ] ;;
esac
SH
put( "$d/bin/qrencode", "#!/bin/sh\necho QR-OUTPUT\n", 0755 );
# csf palsu meminta kunci CSF-ID seperti csf --vpn yang asli. Bila pemanggil memegang kunci dan
# tidak memberi tahu anaknya, take_lock menunggu selamanya (deadlock): terdeteksi lewat timeout.
put( "$d/bin/csf", <<'SH', 0755 );
#!/bin/sh
echo "csf $*" >> "$FAKE/log"
timeout 5 perl -I src -MConfigServer::IdTools -e 'ConfigServer::IdTools::take_lock( ); 1' || echo "LOCK-DEADLOCK" >> "$FAKE/log"
SH

$ENV{FAKE}            = $d;
$ENV{CSFID_WGDIR}     = "$d/wg";
$ENV{CSFID_WG}        = "$d/bin/wg";
$ENV{CSFID_WGQUICK}   = "$d/bin/wg-quick";
$ENV{CSFID_SYSTEMCTL} = "$d/bin/systemctl";
$ENV{CSFID_QRENCODE}  = "$d/bin/qrencode";
$ENV{CSFID_CSF}       = "$d/bin/csf";
$ENV{CSFID_STATE}     = "$d/state";
$ENV{CSFID_NOROOT}    = 1;
$ENV{CSFID_NOAPT}     = 1;
$ENV{CSFID_NOBACKUP}  = 1;
$ENV{CSFID_BACKUPDIR} = $d;

require_ok( 'ConfigServer::WgTools' );
my $W = 'ConfigServer::WgTools';

# jalankan fungsi, tangkap stdout; kembalikan ( keluaran, galat )
sub cap
{
    my ( $code ) = @_;
    # STDOUT harus tetap punya fd sungguhan (bukan skalar), supaya proses anak tidak kacau
    my $f = "$d/capture.txt";
    open( my $save, '>&', \*STDOUT );
    open( STDOUT, '>', $f ) or die;
    my $r = eval { $code->( ) };
    my $err = $@;
    close STDOUT; open( STDOUT, '>&', $save );
    return ( get( $f ), $err, $r );
}

# --- validasi ---------------------------------------------------------
ok( $W->can('valid_name')->( 'budi' ), 'nama sederhana' );
ok( $W->can('valid_name')->( 'hp-budi_2' ), 'nama dengan - dan _' );
ok( !$W->can('valid_name')->( "budi\n" ), 'newline ditolak' );
ok( !$W->can('valid_name')->( '../etc' ), 'path traversal ditolak' );
ok( !$W->can('valid_name')->( 'a b' ), 'spasi ditolak' );
ok( !$W->can('valid_name')->( '-x' ), 'awalan - ditolak' );
ok( !$W->can('valid_name')->( 'x' x 33 ), 'terlalu panjang ditolak' );
ok( $W->can('valid_endpoint')->( 'vpn.example.com' ), 'endpoint domain' );
ok( $W->can('valid_endpoint')->( '203.0.113.7' ), 'endpoint IPv4' );
ok( !$W->can('valid_endpoint')->( 'a;rm -rf' ), 'endpoint berbahaya ditolak' );
ok( !$W->can('valid_endpoint')->( 'nodot' ), 'nama tanpa titik ditolak' );
ok( $W->can('valid_key')->( 'A' x 43 . '=' ), 'kunci valid' );
ok( !$W->can('valid_key')->( 'pendek=' ), 'kunci pendek ditolak' );
ok( $W->can('is_private_ip')->( '192.168.1.5' ), 'IP privat' );
ok( !$W->can('is_private_ip')->( '203.0.113.7' ), 'IP publik' );

# --- subnet dan alokasi IP ---------------------------------------------
is( ( $W->can('parse_subnet')->( '10.7.0.5/24' ) )[0], '10.7.0.0', 'jaringan dinormalkan' );
is( scalar( () = $W->can('parse_subnet')->( '10.7.0.0/30' ) ), 0, 'prefix terlalu kecil ditolak' );
is( scalar( () = $W->can('parse_subnet')->( '10.7.0.0/8' ) ), 0, 'prefix terlalu besar ditolak' );
is( $W->can('server_address')->( '10.7.0.0/24' ), '10.7.0.1/24', 'alamat server' );
is( $W->can('next_free_ip')->( '10.7.0.0/24', '10.7.0.1/24' ), '10.7.0.2', 'IP pertama .2' );
is( $W->can('next_free_ip')->( '10.7.0.0/24', '10.7.0.1/24', '10.7.0.2/32', '10.7.0.4/32' ), '10.7.0.3', 'celah terisi' );
is( $W->can('next_free_ip')->( '10.7.0.0/29', '10.7.0.1/29', map { "10.7.0.$_/32" } 2..6 ), undef, 'subnet penuh' );

# --- install -----------------------------------------------------------
{
    my ( $o, $e ) = cap( sub { $W->can('do_install')->( '--endpoint', 'vpn.example.com', '--port', '51821' ) } );
    is( $e, '', 'install tanpa galat' ) or diag( $e );
    ok( -e "$d/wg/wg0.conf", 'wg0.conf dibuat' );
    is( sprintf( '%04o', ( stat "$d/wg/wg0.conf" )[2] & 07777 ), '0600', 'wg0.conf mode 0600' );
    is( sprintf( '%04o', ( stat "$d/wg" )[2] & 07777 ), '0700', 'direktori wireguard 0700' );
    like( get( "$d/wg/wg0.conf" ), qr/ListenPort = 51821/, 'port tertulis' );
    like( get( "$d/wg/wg0.conf" ), qr/Address = 10\.7\.0\.1\/24/, 'alamat server' );
    like( get( "$d/wg/wg0.conf" ), qr/PrivateKey = [A-Za-z0-9]{43}=/, 'kunci privat server' );
    like( get( "$d/log" ), qr/csf --vpn wireguard on 51821 10\.7\.0\.0\/24/, 'firewall diaktifkan lewat csf --vpn' );
    unlike( get( "$d/log" ), qr/LOCK-DEADLOCK/, 'install: csf --vpn tidak deadlock pada kunci CSF-ID' );
    like( get( "$d/log" ), qr/systemctl enable --now wg-quick\@wg0/, 'layanan diaktifkan' );

    ( $o, $e ) = cap( sub { $W->can('do_install')->( '--endpoint', 'vpn.example.com' ) } );
    like( $e, qr/sudah dipasang/, 'install kedua ditolak' );
}

# --- add ---------------------------------------------------------------
my $cfile;
{
    my ( $o, $e ) = cap( sub { $W->can('do_add')->( 'budi' ) } );
    is( $e, '', 'add budi tanpa galat' ) or diag( $e );
    $cfile = "$d/wg/csf-wg-clients/budi.conf";
    ok( -e $cfile, 'file klien dibuat' );
    is( sprintf( '%04o', ( stat $cfile )[2] & 07777 ), '0600', 'file klien 0600' );
    is( sprintf( '%04o', ( stat "$d/wg/csf-wg-clients" )[2] & 07777 ), '0700', 'folder klien 0700' );
    my $c = get( $cfile );
    like( $c, qr/Address = 10\.7\.0\.2\/32/, 'klien pertama dapat .2' );
    like( $c, qr/Endpoint = vpn\.example\.com:51821/, 'endpoint di file klien' );
    like( $c, qr/AllowedIPs = 0\.0\.0\.0\/0, ::\/0/, 'full tunnel bawaan' );
    like( $o, qr/QR-OUTPUT/, 'kode QR ditampilkan' );
    like( get( "$d/wg/wg0.conf" ), qr/# csf-wg peer: budi\n\[Peer\]\nPublicKey = .{44}\nPresharedKey = .{44}\nAllowedIPs = 10\.7\.0\.2\/32/, 'peer di server' );
    ok( !-e "$d/synced", 'syncconf tidak dipanggil saat antarmuka mati' ) if !-e "$d/up";

    ( $o, $e ) = cap( sub { $W->can('do_add')->( 'budi' ) } );
    like( $e, qr/sudah ada/, 'nama ganda ditolak' );
    ( $o, $e ) = cap( sub { $W->can('do_add')->( '../x' ) } );
    like( $e, qr/Nama tidak valid/, 'nama berbahaya ditolak' );

    ( $o, $e ) = cap( sub { $W->can('do_add')->( 'siti', '--split' ) } );
    is( $e, '', 'add siti --split' ) or diag( $e );
    like( get( "$d/wg/csf-wg-clients/siti.conf" ), qr/Address = 10\.7\.0\.3\/32/, 'klien kedua .3' );
    like( get( "$d/wg/csf-wg-clients/siti.conf" ), qr/AllowedIPs = 10\.7\.0\.0\/24\n/, 'split tunnel' );
}

# --- kunci tidak bocor ke server ----------------------------------------
{
    my $srv = get( "$d/wg/wg0.conf" );
    my ( $cpriv ) = get( $cfile ) =~ /PrivateKey = (\S+)/;
    unlike( $srv, qr/\Q$cpriv\E/, 'kunci privat klien tidak ada di konfigurasi server' );
}

# --- antarmuka hidup: perubahan diterapkan langsung ---------------------
{
    put( "$d/up", '' );
    my ( $o, $e ) = cap( sub { $W->can('do_add')->( 'andi' ) } );
    is( $e, '', 'add saat antarmuka hidup' ) or diag( $e );
    ok( -e "$d/synced", 'wg syncconf dipanggil' );
    unlike( get( "$d/synced" ), qr/^Address/m, 'masukan syncconf tanpa Address' );
    like( get( "$d/synced" ), qr/AllowedIPs = 10\.7\.0\.4\/32/, 'peer baru ada di syncconf' );
}

# --- list ----------------------------------------------------------------
{
    my ( $o ) = cap( sub { $W->can('do_list')->( ) } );
    like( $o, qr/budi\s+10\.7\.0\.2\/32/, 'list memuat budi' );
    like( $o, qr/siti\s+10\.7\.0\.3\/32/, 'list memuat siti' );
}

# --- del -------------------------------------------------------------------
{
    my ( $o, $e ) = cap( sub { $W->can('do_del')->( 'budi' ) } );
    is( $e, '', 'del budi' ) or diag( $e );
    unlike( get( "$d/wg/wg0.conf" ), qr/csf-wg peer: budi/, 'peer budi hilang dari server' );
    like( get( "$d/wg/wg0.conf" ), qr/csf-wg peer: siti/, 'peer siti tetap ada' );
    ok( !-e $cfile, 'file klien dihapus' );
    unlike( get( "$d/synced" ), qr/10\.7\.0\.2\/32/, 'peer dicabut dari antarmuka hidup' );
    ( $o, $e ) = cap( sub { $W->can('do_del')->( 'budi' ) } );
    like( $e, qr/tidak ditemukan/, 'hapus dua kali ditolak' );

    # IP .2 dipakai ulang
    ( $o, $e ) = cap( sub { $W->can('do_add')->( 'baru' ) } );
    like( get( "$d/wg/csf-wg-clients/baru.conf" ), qr/Address = 10\.7\.0\.2\/32/, 'IP yang bebas dipakai ulang' );
}

# --- layanan ---------------------------------------------------------------
{
    my ( $o, $e ) = cap( sub { $W->can('do_service')->( 'stop' ) } );
    is( $e, '', 'stop' );
    like( get( "$d/log" ), qr/systemctl stop wg-quick\@wg0/, 'systemctl stop dipanggil' );
    ( $o, $e ) = cap( sub { $W->can('do_service')->( 'status' ) } );
    like( $o, qr/mati/, 'status mati' );
    ( $o, $e ) = cap( sub { $W->can('do_service')->( 'start' ) } );
    ( $o, $e ) = cap( sub { $W->can('do_service')->( 'status' ) } );
    like( $o, qr/AKTIF/, 'status aktif' );
    ( $o, $e ) = cap( sub { $W->can('do_service')->( 'hancurkan' ) } );
    like( $e, qr/tidak dikenal/, 'aksi tidak dikenal ditolak' );
}

# --- uninstall ----------------------------------------------------------------
{
    my ( $o, $e ) = cap( sub { $W->can('do_uninstall')->( ) } );
    like( $e, qr/--yes/, 'uninstall tanpa --yes ditolak' );
    ok( -e "$d/wg/wg0.conf", '... dan tidak menghapus apa pun' );
    ( $o, $e ) = cap( sub { $W->can('do_uninstall')->( '--yes' ) } );
    is( $e, '', 'uninstall --yes' ) or diag( $e );
    ok( !-e "$d/wg/wg0.conf", 'wg0.conf dihapus' );
    my @bk = glob( "$d/wireguard-backup-*.tar.gz" );
    is( scalar @bk, 1, 'cadangan dibuat' );
    like( get( "$d/log" ), qr/csf --vpn wireguard off/, 'aturan firewall dicabut' );
    unlike( get( "$d/log" ), qr/LOCK-DEADLOCK/, 'uninstall: csf --vpn tidak deadlock pada kunci CSF-ID' );
    ( $o, $e ) = cap( sub { $W->can('do_add')->( 'x' ) } );
    like( $e, qr/belum dipasang/, 'add setelah uninstall ditolak' );
}

# --- main ----------------------------------------------------------------------
{
    my ( $o, $e, $r ) = cap( sub { $W->can('main')->( 'help' ) } );
    like( $o, qr/csf-wg install/, 'bantuan tampil' );
    is( $r, 0, 'help keluar 0' );
    local *STDERR; my $err = '';
    open( STDERR, '>', \$err );
    ( $o, $e, $r ) = cap( sub { $W->can('main')->( 'ngawur' ) } );
    is( $r, 1, 'perintah salah keluar 1' );
    like( $err, qr/tidak dikenal/, 'pesan galat' );
}

done_testing( );
