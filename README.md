# CSF-ID

Fork komunitas **ConfigServer Security & Firewall (CSF)** dan **LFD** untuk Ubuntu dan Debian modern, dengan konfigurasi bawaan yang lebih aman, perintah tambahan, dan dokumentasi Bahasa Indonesia.

ConfigServer berhenti beroperasi pada 31 Agustus 2025 dan kodenya dirilis di bawah GPLv3. CSF-ID melanjutkan dari fork [Aetherinox/csf-firewall](https://github.com/Aetherinox/csf-firewall) (rilis 16.04). Terima kasih kepada Jonathan Michaelson, Way to the Web Ltd, Aetherinox, dan seluruh kontributor sebelumnya.

> **Status: diuji manual oleh maintainer** pada Ubuntu 22.04, 24.04, 26.04 dan Debian 12, 13 (instalasi dan penggunaan dasar berjalan). Selain itu ada tes unit dan CI (kompilasi modul + tes di kelima OS). Ini proyek baru dan belum diaudit pihak independen: tetap coba di server percobaan dulu, dan buka sesi SSH kedua sebelum mengubah firewall.

## Yang berbeda dari upstream

- Tidak ada pembaruan otomatis dan tidak ada koneksi ke server update pihak ketiga. Pengecekan lisensi sponsor dan semua tautan/iklan sponsor di UI dihapus.
- Kunci privat TLS yang ikut di repo upstream dihapus. UI membuat sertifikat unik dan password acak saat diaktifkan.
- Notifikasi email mati secara bawaan; LFD tetap bekerja. Port masuk bawaan hanya 22, 80, 443.
- Installer mendeteksi dan menonaktifkan **UFW** (sekarang dan saat boot), dengan cadangan aturan.
- Port SSH dideteksi otomatis (`sshd_config`, `ssh.socket`) dan dipantau saat berubah.
- **Mendukung VPN WireGuard dan OpenVPN**: `csf --vpn` mengatur aturan firewall-nya, dan `csf-wg` memasang serta mengelola server WireGuard (tambah/hapus pengguna, start/stop, kode QR) dari satu tempat. Lihat [Server WireGuard lengkap](#server-wireguard-lengkap-csf-wg).
- Mode Cloudflare: 80/443 hanya untuk IP Cloudflare. Lihat [Mode Cloudflare](#mode-cloudflare-csf---cfonly).
- Perintah baru:

| Perintah | Fungsi |
| --- | --- |
| `csf --confirm` | Keluar dari mode TESTING |
| `csf --sshsync [--prune]` | Samakan port SSH firewall dengan sshd |
| `csf --cfonly on\|off\|update\|status` | 80/443 hanya untuk IP Cloudflare |
| `csf --vpn openvpn\|wireguard on\|off\|status` | Izinkan lalu lintas VPN |
| `csf-wg install\|add\|del\|list\|start\|stop` | Pasang dan kelola server WireGuard |
| `csf --ui on\|off\|status` | UI web (mati secara bawaan) |
| `csf --uiallow IP [durasi]` / `--uideny IP` | Izin IP sementara ke UI |

## Fitur tambahan

> Fitur di bawah ini diuji lewat tes otomatis dan uji manual maintainer di Ubuntu 22.04/24.04/26.04 dan Debian 12/13. Setiap lingkungan server berbeda, jadi coba dulu di server percobaan dan simpan satu sesi SSH yang sudah terbuka.

### Mode Cloudflare (`csf --cfonly`)

**Apa itu?** Jika situs Anda berada di belakang Cloudflare (proxy oranye aktif), pengunjung seharusnya hanya mengakses server lewat Cloudflare. Dengan mode ini, port **80 dan 443 hanya bisa dijangkau dari alamat IP Cloudflare**. Siapa pun yang mencoba menembus langsung ke IP server asli (melewati perlindungan WAF/DDoS Cloudflare) akan ditolak firewall.

```bash
sudo csf --cfonly on       # aktifkan
sudo csf --cfonly status   # lihat status
sudo csf --cfonly update   # perbarui daftar IP Cloudflare
sudo csf --cfonly off      # kembalikan 80/443 terbuka untuk semua
```

**Cara kerja:**

1. Mengunduh daftar IP resmi dari `https://www.cloudflare.com/ips-v4` dan `ips-v6` (hanya HTTPS). Daftar divalidasi ketat: satu baris yang bukan CIDR membuat seluruh daftar ditolak.
2. Menghapus 80/443 dari `TCP_IN`/`UDP_IN` (nilai asli disimpan agar bisa dikembalikan).
3. Menulis aturan izin per rentang IP Cloudflare ke `/etc/csf/csf.allow`, di antara penanda `# BEGIN csf-cfonly` dan `# END csf-cfonly`. Baris IPv6 hanya ditulis jika `IPV6="1"`.
4. Timer `csf-cfupdate.timer` memperbarui daftar setiap hari, dan tidak melakukan apa pun jika mode ini tidak aktif.

Jika unduhan gagal, daftar cache terakhir (`/var/lib/csf/cloudflare-ips.cache`) dipakai. Jika cache juga tidak ada, tidak ada yang diubah.

**Perhatikan sebelum mengaktifkan:**

- Record DNS harus **diproksikan** (awan oranye). Record "DNS only" akan tidak bisa diakses.
- Mengakses situs lewat IP server langsung tidak akan berhasil lagi (memang itu tujuannya).
- Validasi sertifikat Let's Encrypt metode HTTP-01 akan gagal. Gunakan metode DNS-01 atau sertifikat Cloudflare Origin.
- Layanan lain di port 80/443 (misalnya monitoring dari luar Cloudflare) ikut terblokir.
- Ini **berbeda** dari `csf --cloudflare`, perintah bawaan upstream untuk integrasi API akun Cloudflare.

### Deteksi otomatis port SSH (`csf --sshsync`)

**Apa itu?** Jika Anda mengganti port SSH (misalnya dari 22 ke 2222) tetapi lupa membukanya di firewall, Anda terkunci dari server sendiri. Fitur ini menyamakan port SSH di firewall dengan port yang benar-benar dipakai sshd.

```bash
sudo csf --sshsync           # samakan sekarang
sudo csf --sshsync --prune   # juga tutup port SSH lama (lakukan setelah port baru terbukti bisa dipakai)
```

**Sumber deteksi:** direktif `Port` di `/etc/ssh/sshd_config` (termasuk `Include` dan `sshd_config.d/`, berhenti di blok `Match`), port yang sedang didengarkan sshd/dropbear (`ss`), dan `ssh.socket` bila SSH memakai socket activation (Ubuntu 22.10+). Jika tidak ada yang terdeteksi, dipakai 22.

**Kapan jalan otomatis** (dua titik):

1. **Saat file konfigurasi SSH disimpan**, lewat `csf-sshsync.path` yang memantau `/etc/ssh/sshd_config`, `sshd_config.d/`, dan drop-in `ssh.socket`. Ini berjalan *sebelum* sshd di-restart, jadi port baru sudah terbuka ketika sshd pindah port.
2. **Setelah layanan ssh/sshd berhasil start**, lewat drop-in systemd. Ini menangkap kasus restart yang baru berhasil belakangan.

**Pengaman:**

- Hanya **menambah** port ke `TCP_IN`/`TCP6_IN`. Port lama tidak dihapus tanpa `--prune`, sehingga sesi dan cadangan akses Anda tetap aman.
- Port 22 tidak ditutup oleh `--prune` bila tidak ada port lain yang terdeteksi (22 hanya tebakan).
- Jika `csf -r` gagal setelah konfigurasi diubah, perintah keluar dengan status gagal dan pesan yang jelas.
- Bergantung pada systemd. Di sistem tanpa systemd, jalankan `csf --sshsync` manual setelah mengubah port.

> Tetap pegang satu sesi SSH yang sudah terbuka saat mengubah port, dan uji sesi baru sebelum menutup yang lama.

### Mode TESTING dan `csf --confirm`

Setelah dipasang, CSF berjalan dalam mode **TESTING**: firewall otomatis dilepas setiap beberapa menit supaya Anda tidak terkunci bila ada salah konfigurasi. LFD tidak mau start pada mode ini. Setelah yakin SSH dan layanan Anda tetap bisa diakses, jalankan:

```bash
sudo csf --confirm
```

Perintah ini menonaktifkan TESTING dan me-restart firewall serta LFD. Jika firewall gagal diterapkan, TESTING dikembalikan ke aktif.

### VPN OpenVPN dan WireGuard (`csf --vpn`)

```bash
sudo csf --vpn openvpn on        # UDP 1194, subnet 10.8.0.0/24
sudo csf --vpn wireguard on      # UDP 51820, subnet 10.7.0.0/24
sudo csf --vpn wireguard on 51821 10.9.0.0/24   # port dan subnet kustom
sudo csf --vpn wireguard status
sudo csf --vpn wireguard off
```

Membuka port VPN, mengizinkan lalu lintas antarmuka `tun+`/`wg+`, menyalakan IP forwarding IPv4, dan memasang NAT (masquerade) lewat blok bertanda di `csfpost.sh`. Aturan ini idempoten. Batasan: hanya NAT IPv4, dan seluruh lalu lintas dari antarmuka VPN diterima, jadi batasi klien VPN dari sisi VPN itu sendiri.

### Server WireGuard lengkap (`csf-wg`)

Selain aturan firewall di atas, `csf-wg` memasang dan mengelola server WireGuard sekaligus, jadi VPN dan firewall diatur dari satu tempat.

```bash
sudo csf-wg install                             # pasang wireguard-tools, buat server, buka firewall, jalankan
sudo csf-wg add budi                            # tambah pengguna: tampil konfigurasi + kode QR
sudo csf-wg add siti --split                    # split tunnel: hanya lalu lintas ke subnet VPN
sudo csf-wg list                                # daftar pengguna dan handshake terakhir
sudo csf-wg show budi                           # tampilkan lagi konfigurasi/QR
sudo csf-wg del budi                            # hapus pengguna dan cabut aksesnya seketika
sudo csf-wg stop | start | restart | status     # layanan wg-quick@wg0
sudo csf-wg uninstall --yes                     # hapus server (cadangan di /root)
```

Yang dilakukan `install`: memasang `wireguard-tools` dan `qrencode` lewat apt, membuat kunci server, menulis `/etc/wireguard/wg0.conf` (mode 0600), memanggil `csf --vpn wireguard on` untuk port UDP, NAT, dan forwarding, lalu mengaktifkan `wg-quick@wg0` saat boot. Subnet bawaan `10.7.0.0/24`, port `51820`, DNS klien `1.1.1.1`.

Catatan:
- Alamat server untuk klien otomatis memakai IP VPS (dari rute lokal). Hanya jika server di belakang NAT atau IP-nya privat akan muncul peringatan; saat itu gunakan `--endpoint IP-PUBLIK-ATAU-DOMAIN`.
- Tiap pengguna mendapat kunci sendiri plus pre-shared key. File klien disimpan di `/etc/wireguard/csf-wg-clients/` (mode 0600) karena berisi kunci privat; hapus pengguna berarti file itu ikut dihapus.
- Penambahan dan penghapusan pengguna diterapkan langsung (`wg syncconf`) tanpa memutus pengguna lain.
- Mode bawaan mengalirkan semua lalu lintas klien lewat VPN (`0.0.0.0/0, ::/0`). Server hanya melakukan NAT IPv4, jadi IPv6 klien sengaja tidak keluar lewat VPN (tidak bocor di luar tunnel).
- Semua lalu lintas dari antarmuka `wg+` diterima firewall; pembatasan akses per pengguna belum ada.
- Jalankan `csf --confirm` setelah memastikan SSH aman agar aturan menjadi permanen.

### UI web (mati secara bawaan)

```bash
sudo csf --ui on                      # sertifikat unik + password acak; mencetak URL, pengguna, password
sudo csf --ui status                  # tampilkan lagi URL, pengguna, password bila UI aktif
sudo csf --uiallow 203.0.113.5 2h     # izinkan satu IP selama 2 jam (1m sampai 30d)
sudo csf --uideny 203.0.113.5         # cabut izin
sudo csf --ui off                     # matikan; password diacak ulang
```

UI memakai HTTPS di port 8666 (bukan 443; port 6666 dihindari karena diblokir Chrome/Firefox) dan **tertutup untuk semua IP** sampai Anda mengizinkan IP tertentu dengan batas waktu. Aktifkan hanya setelah `csf --confirm`: pada mode TESTING atau saat firewall dihentikan, port UI terbuka untuk umum. UI setara akses root ke firewall, jadi gunakan password yang kuat dan matikan bila tidak dipakai. Detail risiko ada di [docs-id/keamanan.md](docs-id/keamanan.md).

## Pemasangan

Ubuntu 22.04/24.04/26.04 atau Debian 12/13, sebagai root (atau dengan `sudo`):

```sh
sudo apt-get update
sudo apt-get install -y git perl iptables ipset iproute2 curl openssl ca-certificates unzip \
  libwww-perl libio-socket-ssl-perl libio-socket-inet6-perl libnet-libidn-perl libsocket6-perl

git clone https://github.com/wayan02/csf-firewall.git
cd csf-firewall/src
sudo sh install.sh
```

Perhatian: installer **menonaktifkan UFW** (dengan cadangan di `/root/ufw-backup-*.tar.gz`) dan membuka port SSH yang sedang dipakai. Buka sesi SSH kedua sebelum menjalankannya.

### Alternatif: paket `.deb` dari GitHub Release (lewat apt)

```sh
wget https://github.com/wayan02/csf-firewall/releases/latest/download/csf-id_all.deb
sudo apt install ./csf-id_all.deb
```

`apt` memasang dependensi otomatis. Paket menjalankan installer yang sama, jadi UFW juga dinonaktifkan. Verifikasi berkas dengan `SHA256SUMS` di halaman rilis: `sha256sum -c --ignore-missing SHA256SUMS`.

Ini memasang berkas lokal; belum ada repo apt, jadi `apt upgrade` tidak memperbarui paket ini. Untuk memperbarui gunakan `sudo csf --update` (lihat [Memperbarui](#memperbarui)). Bangun sendiri dari sumber: `sh packaging/build-deb.sh`.

CSF mulai dalam **mode TESTING** (firewall dilepas otomatis dalam beberapa menit). Setelah memastikan SSH masih bisa masuk dari sesi baru: `sudo csf --confirm`.

## Memperbarui

Pembaruan **tidak mengubah konfigurasi Anda** dan **tidak perlu memasang dari awal**: file konfigurasi (`/etc/csf/csf.conf`, `csf.allow`, `csf.deny`, dan lainnya) tidak ditimpa, hanya kode di `/usr/sbin` dan `/usr/local/csf/lib` yang diganti. Tidak ada pembaruan otomatis: Anda yang memutuskan kapan memperbarui.

```sh
sudo csf --update --check    # lihat apakah ada versi baru (tidak mengubah apa pun)
sudo csf --update            # perbarui (menanyakan konfirmasi)
```

`csf --update` mengerjakan, berurutan: mengambil info rilis terbaru dari GitHub (HTTPS, hanya repo ini), mencadangkan `/etc/csf` ke `/root/csf-backup-*.tar.gz` (mode 0600), mengunduh paket dan **memeriksa SHA256**-nya, memasang dengan `apt-get`, lalu menjalankan `csf -r` dan merestart LFD. Jika cadangan, unduhan, atau pemeriksaan SHA256 gagal, tidak ada yang diubah. Tambahkan `--yes` untuk melewati pertanyaan (mis. dari skrip). Perintah ini hanya untuk Debian/Ubuntu yang dipasang lewat `.deb`.

Setelah selesai, **buka sesi SSH baru** dan pastikan Anda masih bisa masuk sebelum menutup sesi lama. Biarkan satu sesi SSH tetap terbuka selama pembaruan.

> Catatan keamanan: SHA256 memastikan paket tidak rusak atau terpotong saat diunduh. Ia berasal dari rilis yang sama, jadi tidak melindungi bila akun GitHub proyek ini sendiri disusupi. Baca [CHANGELOG-ID.md](CHANGELOG-ID.md) sebelum memperbarui di server penting.

Pengecualian yang perlu diketahui:
- Nilai bawaan baru **tidak** otomatis menggantikan nilai yang sudah ada di `csf.conf`. Contohnya, server yang masih memakai `UI_PORT = "6666"` (diblokir Chrome/Firefox) perlu menjalankan `sudo csf --ui on` sekali; ini memindahkan port ke 8666 dan membuat password UI baru.
- Mode `TESTING` tidak berubah. Bila sudah `csf --confirm`, tetap permanen.
- Versi lama (sebelum `csf --update` ada) belum punya perintah ini: pasang sekali secara manual, lalu seterusnya cukup `csf --update`.

**Cara manual** (bila `csf --update` tidak bisa dipakai, atau instalasi dari sumber). Pemeriksaan checksum harus menampilkan `csf-id_all.deb: OK`. Tempel perintah satu per satu bila konsol Anda memotong baris panjang:

```sh
sudo cp -a /etc/csf /root/csf-backup-$(date +%F-%H%M)
cd "$(mktemp -d)"
B=https://github.com/wayan02/csf-firewall/releases/latest/download
wget $B/csf-id_all.deb $B/SHA256SUMS
sha256sum -c --ignore-missing SHA256SUMS
sudo apt install ./csf-id_all.deb
sudo csf -r && sudo systemctl restart lfd
```

Dari sumber (`git clone`): `cd csf-firewall && git pull && cd src && sudo sh install.sh`.

**Mengembalikan bila ada masalah:**

```sh
sudo systemctl stop lfd
sudo rm -rf /etc/csf && sudo tar -xzf /root/csf-backup-TANGGAL.tar.gz -C /     # atau: sudo cp -a /root/csf-backup-TANGGAL /etc/csf
sudo csf -r && sudo systemctl start lfd
```

Untuk kembali ke versi kode sebelumnya, pasang `.deb` rilis lama dari halaman Releases dengan `sudo apt install --allow-downgrades ./csf-id_all.deb`.

## Dokumentasi

Dalam Bahasa Indonesia, di [`docs-id/`](docs-id/index.md): instalasi, panduan perintah, Cloudflare, VPN, UI, dan pemulihan bila terkunci.

README upstream asli disimpan di [`README.upstream.md`](README.upstream.md); beberapa tautan dan perintah di dalamnya merujuk ke proyek upstream, bukan CSF-ID.

## Keterbatasan yang diketahui

- Backend firewall adalah `iptables` (di sistem modern berupa `iptables-nft`). Backend nftables native belum ada.
- Kode UI web (CGI Perl) belum diaudit keamanannya. Jangan biarkan menyala terus di server publik.
- Panel hosting (cPanel, DirectAdmin, dan sebagainya) tidak menjadi target dan tidak diuji.

## Kontribusi dan keamanan

Laporkan bug lewat issue. Untuk kerentanan keamanan, jangan buka issue publik; lihat [SECURITY.md](SECURITY.md).

## Lisensi

GNU General Public License v3.0 atau yang lebih baru. Lihat [LICENSE.md](LICENSE.md). Hak cipta asli tetap pada pemegang masing-masing.
