# CSF-ID

Fork komunitas **ConfigServer Security & Firewall (CSF)** dan **LFD** untuk Ubuntu dan Debian modern, dengan konfigurasi bawaan yang lebih aman, perintah tambahan, dan dokumentasi Bahasa Indonesia.

ConfigServer berhenti beroperasi pada 31 Agustus 2025 dan kodenya dirilis di bawah GPLv3. CSF-ID melanjutkan dari fork [Aetherinox/csf-firewall](https://github.com/Aetherinox/csf-firewall) (rilis 16.04). Terima kasih kepada Jonathan Michaelson, Way to the Web Ltd, Aetherinox, dan seluruh kontributor sebelumnya.

> **Status: belum diuji penuh.** Logika tambahan punya tes unit, dan CI menjalankan kompilasi modul serta tes di Ubuntu 22.04/24.04/26.04 dan Debian 12/13. Tetapi instalasi nyata, aturan iptables, unit systemd, dan UI **belum pernah diuji di server sungguhan**. Coba di VM dulu, jangan langsung di produksi, dan buka sesi SSH kedua sebelum mengubah firewall.

## Yang berbeda dari upstream

- Tidak ada pembaruan otomatis dan tidak ada koneksi ke server update pihak ketiga. Pengecekan lisensi sponsor dan semua tautan/iklan sponsor di UI dihapus.
- Kunci privat TLS yang ikut di repo upstream dihapus. UI membuat sertifikat unik dan password acak saat diaktifkan.
- Notifikasi email mati secara bawaan; LFD tetap bekerja. Port masuk bawaan hanya 22, 80, 443.
- Installer mendeteksi dan menonaktifkan **UFW** (sekarang dan saat boot), dengan cadangan aturan.
- Port SSH dideteksi otomatis (`sshd_config`, `ssh.socket`) dan dipantau saat berubah.
- Perintah baru:

| Perintah | Fungsi |
| --- | --- |
| `csf --confirm` | Keluar dari mode TESTING |
| `csf --sshsync [--prune]` | Samakan port SSH firewall dengan sshd |
| `csf --cfonly on\|off\|update\|status` | 80/443 hanya untuk IP Cloudflare |
| `csf --vpn openvpn\|wireguard on\|off\|status` | Izinkan lalu lintas VPN |
| `csf --ui on\|off\|status` | UI web (mati secara bawaan) |
| `csf --uiallow IP [durasi]` / `--uideny IP` | Izin IP sementara ke UI |

## Pemasangan

```sh
sudo apt-get install -y perl iptables ipset iproute2 curl openssl ca-certificates \
  libwww-perl libio-socket-ssl-perl libio-socket-inet6-perl libnet-libidn-perl libsocket6-perl
git clone <URL-repo-ini> csf-id && cd csf-id/src
sudo sh install.sh
```

Atau bangun paket: `sh packaging/build-deb.sh`, lalu `sudo apt install ./dist/csf-id_*.deb`.

CSF mulai dalam **mode TESTING** (firewall dilepas otomatis dalam beberapa menit). Setelah memastikan SSH masih bisa masuk dari sesi baru: `sudo csf --confirm`.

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
