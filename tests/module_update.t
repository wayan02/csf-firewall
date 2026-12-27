#!/usr/bin/perl
# Uji csf --update (do_update) tanpa jaringan dan tanpa root:
# curl, apt-get, systemctl, dan csf diganti skrip palsu.
use strict;
use warnings;
use Test::More;
use File::Temp qw( tempdir );
use lib 'src';

use ConfigServer::IdTools;
my $I = 'ConfigServer::IdTools';

sub put { my ( $f, $t, $m ) = @_; open my $o, '>', $f or die "$f: $!"; print $o $t; close $o; chmod( $m // 0644, $f ) }
sub get { my ( $f ) = @_; open my $i, '<', $f or return ''; local $/; my $c = <$i>; close $i; return $c }

# --- versi ---------------------------------------------------------------------
is( $I->can('compare_versions')->( 'v16.04-id2', '16.04+id1' ), 1, 'id2 > id1' );
is( $I->can('compare_versions')->( 'v16.04-id1', '16.04+id1' ), 0, 'sama' );
is( $I->can('compare_versions')->( 'v16.04-id1', '16.04+id2' ), -1, 'lebih lama' );
is( $I->can('compare_versions')->( 'v16.10-id1', '16.4+id9' ), 1, 'komponen dibandingkan sebagai angka' );
is( $I->can('compare_versions')->( 'v17.0-id1', '16.99+id9' ), 1, 'mayor lebih tinggi menang' );
is( $I->can('compare_versions')->( 'latest', '16.04+id1' ), undef, 'format tidak dikenal' );
is( $I->can('compare_versions')->( 'v16.04-id1', '16.04' ), 1, 'versi lama tanpa +idN dianggap revisi 0' );
is( $I->can('compare_versions')->( 'v16.05-id1', '16.04+id9' ), 1, 'versi dasar lebih tinggi menang atas revisi' );
is( $I->can('compare_versions')->( 'v16.04-id1', '(tidak diketahui)' ), undef, 'versi terpasang tak dikenal' );

# --- lingkungan palsu -------------------------------------------------------------
my $d = tempdir( CLEANUP => 1 );
mkdir "$_" for "$d/serve", "$d/conf", "$d/bk", "$d/state";
put( "$d/conf/csf.conf", "TESTING = \"0\"\n" );
put( "$d/conf/version.txt", "16.04+id1\n" );

my $deb = "payload-deb-" . ( 'x' x 100 );
put( "$d/serve/csf-id_all.deb", $deb );
require Digest::SHA;
my $sha = Digest::SHA::sha256_hex( $deb );
put( "$d/serve/SHA256SUMS", "$sha  csf-id_all.deb\n" );

sub write_api
{
    my ( $tag, $prefix ) = @_;
    $prefix //= 'https://dl.example/';
    put( "$d/serve/latest.json", qq({"tag_name":"$tag","assets":[{"name":"csf-id_all.deb","browser_download_url":"${prefix}csf-id_all.deb"},{"name":"SHA256SUMS","browser_download_url":"${prefix}SHA256SUMS"}]}) );
}

put( "$d/curl", <<'SH', 0755 );
#!/bin/sh
# curl palsu: -o DEST URL ; URL dipetakan ke berkas di $FAKE/serve
while [ $# -gt 0 ]; do case "$1" in -o) out="$2"; shift;; https://*) url="$1";; esac; shift; done
echo "curl $url" >> "$FAKE/log"
case "$url" in
  *api.example*) f=latest.json;;
  *) f=$(basename "$url");;
esac
[ -e "$FAKE/serve/$f" ] || exit 22
cp "$FAKE/serve/$f" "$out"
SH
put( "$d/apt-get", <<'SH', 0755 );
#!/bin/sh
echo "apt-get $*" >> "$FAKE/log"
# kunci CSF-ID tidak boleh sedang dipegang oleh proses induk (postinst memakainya)
if ! flock -n -x "$FAKE/state/idtools.lock" true; then echo "LOCK-DIPEGANG" >> "$FAKE/log"; exit 1; fi
cp "$FAKE/newversion.txt" "$FAKE/conf/version.txt"
SH
put( "$d/newversion.txt", "16.04+id2\n" );
put( "$d/systemctl", "#!/bin/sh\necho \"systemctl \$*\" >> \"\$FAKE/log\"\n", 0755 );
put( "$d/csf", "#!/bin/sh\necho \"csf \$*\" >> \"\$FAKE/log\"\n", 0755 );

$ENV{FAKE}               = $d;
$ENV{CSFID_CURL}         = "$d/curl";
$ENV{CSFID_APTGET}       = "$d/apt-get";
$ENV{CSFID_SYSTEMCTL}    = "$d/systemctl";
$ENV{CSFID_CSF}          = "$d/csf";
$ENV{CSFID_VERSION}      = "$d/conf/version.txt";
$ENV{CSFID_IDVERSION}    = "$d/conf/csfid-version.txt";
$ENV{CSFID_CONFDIR}      = "$d/conf";
$ENV{CSFID_BACKUPDIR}    = "$d/bk";
$ENV{CSFID_STATE}        = "$d/state";
$ENV{CSFID_UPDATE_API}   = 'https://api.example/latest';
$ENV{CSFID_UPDATE_PREFIX} = 'https://dl.example/';

sub run_update
{
    my ( @a ) = @_;
    my $f = "$d/out.txt";
    open( my $save, '>&', \*STDOUT );
    open( my $sin, '<&', \*STDIN );
    open( STDIN, '<', '/dev/null' );
    open( STDOUT, '>', $f ) or die;
    my $r = eval { $I->can('do_update')->( @a ) };
    my $e = $@;
    close STDOUT; open( STDOUT, '>&', $save ); open( STDIN, '<&', $sin );
    return ( get( $f ), $e );
}
sub logtxt { get( "$d/log" ) }
sub reset_log { unlink "$d/log" }

# --- pemasangan lama: hanya version.txt "16.04" (tanpa csfid-version.txt) ---------------------
put( "$d/conf/version.txt", "16.04\n" );
write_api( 'v16.04-id1' );
{
    my ( $o, $e ) = run_update( '--check' );
    is( $e, '', 'check pada pemasangan lama tanpa galat' ) or diag( $e );
    like( $o, qr/Versi terpasang : 16\.04\n/, 'versi lama tampil apa adanya' );
    like( $o, qr/lebih baru/, 'pemasangan lama ditawari pembaruan' );
}
put( "$d/conf/version.txt", "16.04+id1\n" );

# --- --check: tidak mengubah apa pun --------------------------------------------
write_api( 'v16.04-id2' );
{
    my ( $o, $e ) = run_update( '--check' );
    is( $e, '', 'check tanpa galat' ) or diag( $e );
    like( $o, qr/Versi terpasang : 16\.04\+id1/, 'versi terpasang tampil' );
    like( $o, qr/Rilis terbaru   : v16\.04-id2/, 'rilis terbaru tampil' );
    like( $o, qr/lebih baru/, 'diberi tahu ada versi lebih baru' );
    unlike( logtxt( ), qr/apt-get/, 'check tidak memasang apa pun' );
    is( scalar( () = glob( "$d/bk/*" ) ), 0, 'check tidak membuat cadangan' );
}

# --- sudah terbaru ------------------------------------------------------------------
write_api( 'v16.04-id1' );
{
    my ( $o, $e ) = run_update( '--yes' );
    like( $o, qr/Sudah versi terbaru/, 'sudah terbaru' );
    unlike( logtxt( ), qr/apt-get/, 'tidak memasang bila sudah terbaru' );
}

# --- tanpa --yes dan tanpa terminal ------------------------------------------------------
write_api( 'v16.04-id2' ); reset_log( );
{
    my ( $o, $e ) = run_update( );
    like( $e, qr/--yes/, 'tanpa terminal wajib --yes' );
    unlike( logtxt( ), qr/apt-get/, '... dan tidak memasang' );
}

# --- SHA256 tidak cocok ---------------------------------------------------------------------
reset_log( );
put( "$d/serve/SHA256SUMS", ( '0' x 64 ) . "  csf-id_all.deb\n" );
{
    my ( $o, $e ) = run_update( '--yes' );
    like( $e, qr/SHA256 paket TIDAK cocok/, 'sha256 salah membatalkan' );
    unlike( logtxt( ), qr/apt-get/, 'paket tidak dipasang bila sha256 salah' );
    is( get( "$d/conf/version.txt" ), "16.04+id1\n", 'versi tetap' );
}
put( "$d/serve/SHA256SUMS", "$sha  csf-id_all.deb\n" );

# --- alamat unduhan di luar repo ditolak --------------------------------------------------------
reset_log( );
write_api( 'v16.04-id2', 'https://evil.example/' );
{
    my ( $o, $e ) = run_update( '--yes' );
    like( $e, qr/di luar repo/, 'URL di luar repo ditolak' );
    unlike( logtxt( ), qr/evil/, 'tidak mengunduh dari alamat asing' );
}
write_api( 'v16.04-id2' );

# --- pembaruan penuh -------------------------------------------------------------------------------
reset_log( );
{
    my ( $o, $e ) = run_update( '--yes' );
    is( $e, '', 'update --yes tanpa galat' ) or diag( $e . logtxt( ) );
    my @bk = glob( "$d/bk/csf-backup-*.tar.gz" );
    is( scalar @bk, 1, 'cadangan dibuat' );
    is( sprintf( '%04o', ( stat $bk[0] )[2] & 07777 ), '0600', 'cadangan mode 0600' );
    my $list = `tar -tzf $bk[0] 2>&1`;
    like( $list, qr/csf\.conf/, 'cadangan memuat csf.conf' );
    like( $o, qr/SHA256 paket cocok/, 'sha256 diperiksa' );
    like( logtxt( ), qr/apt-get install -y --reinstall \S+csf-id_all\.deb/, 'apt-get memasang paket yang diunduh dengan --reinstall (versi sama pun terpasang)' );
    unlike( logtxt( ), qr/LOCK-DIPEGANG/, 'kunci dilepas sebelum apt-get (tidak deadlock dengan postinst)' );
    like( logtxt( ), qr/csf -r/, 'csf -r dijalankan' );
    like( logtxt( ), qr/systemctl restart lfd/, 'lfd direstart' );
    like( $o, qr/Versi sekarang: 16\.04\+id2/, 'versi baru dilaporkan' );
    is( get( "$d/conf/csf.conf" ), "TESTING = \"0\"\n", 'csf.conf tidak berubah' );
}

done_testing( );
