# Audit keamanan internal (16.04+id1)

**Cakupan dan batasan.** Audit ini dikerjakan oleh pengelola dengan bantuan alat otomatis: pemindaian pola rahasia, tinjauan kode yang ditulis CSF-ID, dan tinjauan terarah pada server UI dan jalur keluar jaringan. **Bukan audit independen**, tidak ada uji penetrasi dinamis, dan kode upstream yang besar (`lfd.pl` sekitar 16.000 baris, `csf.pl` sekitar 8.500, `DisplayUI.pm` sekitar 5.000) **tidak ditinjau menyeluruh**. Jangan anggap UI web "sudah diaudit".

## Temuan yang sudah diperbaiki

| # | Temuan | Perbaikan |
| --- | --- | --- |
| 1 | Auto-update aktif secara bawaan dan mengunduh kode dari domain milik maintainer fork (`download.configserver.dev`), risiko rantai pasok | `AUTO_UPDATES=0`, server update diarahkan ke host `.invalid`, `csf -u`/`-c` menolak, cron cek versi tidak dipasang |
| 2 | Dua kunci privat TLS ikut di repo (`src/ui/server.key`, `src/ui/ssl-expired/server.key`) sehingga dipakai semua orang | Dihapus; `csf --ui on` membuat kunci unik per server |
| 3 | UI: username/password bawaan, TLS 1.0/1.1 dan sandi lemah (RC4, MEDIUM) diizinkan | Password acak 24 karakter; `UI_SSL_VERSION` tanpa TLS 1.0/1.1; `UI_CIPHER` tanpa RC4/3DES/MD5/LOW |
| 4 | Cookie sesi tanpa `HttpOnly` dan `SameSite` | `Secure; HttpOnly; SameSite=Strict; Path=/` |
| 5 | Tidak ada header keamanan; ID sesi ada di path URL sehingga dapat bocor lewat `Referer` | `Referrer-Policy: no-referrer`, `X-Frame-Options: SAMEORIGIN`, `X-Content-Type-Options: nosniff`, `Cache-Control: no-store` |
| 6 | Token sesi dan cookie dibuat dengan `rand()` Perl | Diganti `/dev/urandom` (32 karakter). Catatan: upstream memanggil `srand` per login sehingga risikonya sebenarnya rendah; tetap diganti |
| 7 | Perbandingan username/password dengan `eq` (bocor waktu) | Perbandingan waktu-konstan |
| 8 | `$FORM{timeout}` dicetak tanpa escape di halaman UI (XSS terpantul, perlu token CSRF dan sesi sah) | Di-escape di dua tempat |
| 9 | UI dan CLI menghubungi `license.configserver.dev` (pengecekan lisensi sponsor), memuat tautan, iklan, dan tombol sponsor upstream | Pengecekan dimatikan; tab Insiders, iklan blocklist, tombol footer, dan kotak donasi dihapus |
| 10 | `csf.conf` (berisi `UI_PASS`) terpasang dengan mode 0644, dapat dibaca user lokal mana pun | Installer mengatur 0600; `csf --ui on` mengatur ulang 0600; cadangan `*.bak-idtools` mewarisi mode aslinya |
| 11 | CI upstream: 17 workflow yang memakai token dan bot milik Aetherinox, termasuk `history-clean` dan `deploy-clean` yang destruktif | Dihapus; diganti `ci.yml` bertoken minimal (`contents: read`) |
| 12 | Dua proses (timer dan perintah manual) dapat menulis `csf.conf`/`csf.allow` bersamaan sehingga perubahan hilang | `flock` eksklusif pada setiap perintah CSF-ID yang menulis |

## Kode CSF-ID yang ditinjau

- Semua perintah luar dijalankan dengan daftar argumen (`system LIST`, `open '-|' LIST`), tanpa shell.
- Semua masukan (IP, CIDR, port, durasi, subnet) divalidasi ketat sebelum dipakai; nilai yang mengandung tanda kutip atau baris baru ditolak saat menulis `csf.conf`.
- Daftar IP Cloudflare diunduh lewat HTTPS (`--proto =https`, verifikasi sertifikat bawaan curl), dan **satu baris tidak valid membatalkan seluruh daftar**, sehingga isi unduhan tidak bisa menyisipkan baris ke `csf.allow`.
- Penulisan file memakai file sementara lalu `rename`, dengan mode dipertahankan.
- Bila unduhan Cloudflare gagal dan tidak ada cache, tidak ada perubahan dibuat.
- Tes unit mencakup kasus injeksi (`1.2.3.4; rm -rf /`, nilai dengan baris baru, subnet berbahaya).

## Risiko yang diketahui dan belum ditangani

- **UI terbuka untuk semua bila firewall tidak aktif** (mode TESTING, `csf -f`, atau csf berhenti). Port UI bergantung pada firewall untuk pembatasan IP. `--ui on` memberi peringatan saat TESTING aktif.
- **UI = akses root.** Siapa pun yang berhasil login dapat mengubah konfigurasi firewall, yang memungkinkan eksekusi perintah sebagai root lewat fitur seperti skrip pre/post. Perlakukan kredensial UI sebagai kredensial root.
- Whitelist IP tidak melindungi dari penyerang yang berbagi IP (NAT operator, jaringan kantor).
- Sertifikat UI self-signed; pengguna harus memverifikasi sidik jari sendiri.
- `csf --cfonly` mempercayai daftar IP dari `cloudflare.com` pada saat unduhan.
- `csf --vpn` menerima **semua** lalu lintas dari interface VPN.
- Fitur pencarian negara (`CC_*`) memakai `api.db-ip.com` dan `ipdeny.com` bila dinyalakan (mati secara bawaan).

## Belum ditinjau

- Implementasi CSRF di `DisplayUI.pm` (hanya terlihat ada, dengan tes upstream `sub_displayui_csrf.t`).
- Penghitung login gagal dan pemblokiran UI (`UI_RETRY`, `UI_BAN`) di proses anak.
- Parsing log oleh LFD (regex pada masukan yang dikendalikan penyerang, mis. nama pengguna di log SSH) dan injeksi log.
- Fitur cluster (kontrol jarak jauh bersifat root), integrasi panel hosting, dan penanganan file sementara di kode upstream.
- Pemasangan nyata: skrip `postinst`/installer berjalan sebagai root. Sudah dicoba manual di kelima OS target, tetapi belum diaudit independen.

## Cara membantu

Laporkan lewat [SECURITY.md](../SECURITY.md). Tinjauan independen atas UI web dan parsing log LFD paling dibutuhkan.

## Pembaruan (`csf --update`)

- Hanya berjalan saat pengguna menjalankannya; tidak ada timer, cron, atau pembaruan otomatis.
- Menghubungi `api.github.com` (info rilis) dan `github.com/wayan02/csf-firewall/releases/download/` (paket) lewat HTTPS. Alamat unduhan dari balasan API ditolak bila tidak berawalan alamat repo ini.
- Paket diperiksa dengan SHA256 dari `SHA256SUMS` rilis yang sama sebelum dipasang. Ini melindungi dari berkas rusak/terpotong, **bukan** dari penyusupan akun GitHub proyek (paket dan checksum berasal dari tempat yang sama). Belum ada tanda tangan GPG.
- Paket dijalankan sebagai root lewat `apt-get install` (postinst menjalankan installer). Sebelumnya `/etc/csf` dicadangkan ke `/root/csf-backup-*.tar.gz` (0600); bila cadangan, unduhan, atau pemeriksaan SHA256 gagal, tidak ada yang diubah.
- Permintaan ke GitHub membuka alamat IP server dan user-agent `csf-id-update`; tidak ada data lain yang dikirim.
