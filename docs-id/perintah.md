# Panduan perintah `csf`

Semua perintah dijalankan sebagai root (`sudo csf ...`). `csf --help` menampilkan ringkasannya.

## Status dan kontrol firewall

| Perintah | Fungsi |
| --- | --- |
| `csf -l` | Tampilkan aturan iptables (IPv4) |
| `csf -l6` | Tampilkan aturan ip6tables (IPv6) |
| `csf -s` | Mulai firewall |
| `csf -f` | Hentikan dan kosongkan aturan firewall |
| `csf -r` | Restart firewall (jalankan setelah mengubah konfigurasi) |
| `csf -ra` | Restart csf lalu LFD |
| `csf -x` / `csf -e` | Nonaktifkan / aktifkan csf dan LFD sepenuhnya |
| `csf -v` | Versi |
| `csf -c` | Periksa rilis terbaru di GitHub (sama dengan `csf --update --check`; tidak mengubah apa pun) |
| `csf -u` / `csf --update [--yes]` | Perbarui ke rilis terbaru: cadangan `/etc/csf`, verifikasi SHA256, pasang, terapkan. Hanya manual |
| `csf --confirm` | Keluar dari mode TESTING |

> `csf -f` membuat server tanpa firewall. LFD dapat menyalakannya kembali.

## Membuka dan menutup port

Port diatur lewat daftar `TCP_IN`, `TCP_OUT`, `UDP_IN`, `UDP_OUT` (IPv6: `TCP6_IN` dan seterusnya) di `/etc/csf/csf.conf`.

```sh
sudo csf --addport TCP_IN:8080      # buka 8080/tcp masuk
sudo csf --addport UDP_IN:5353      # buka 5353/udp masuk
sudo csf --removeport TCP_IN:8080   # tutup lagi
sudo csf --listports                # daftar port yang dibuka
sudo csf -r                         # terapkan
```

Lihat proses yang sedang listen di server: `sudo csf -p`.

Membuka port untuk satu IP saja, tanpa membuka untuk umum, ditulis di `/etc/csf/csf.allow`:

```
tcp|in|d=3306|s=203.0.113.10
```

Format: `protokol|arah|d=port|s=IP`. Jalankan `csf -r` sesudahnya.

## Mengizinkan dan memblokir IP

```sh
sudo csf -a 203.0.113.10 "kantor"     # izinkan permanen (csf.allow)
sudo csf -ar 203.0.113.10             # hapus dari daftar izin
sudo csf -d 198.51.100.7 "scanner"    # blokir permanen (csf.deny)
sudo csf -dr 198.51.100.7             # buka blokir
sudo csf -g 198.51.100.7              # cari IP/port di aturan aktif
```

Sementara (durasi: detik, atau akhiran `m`, `h`, `d`):

```sh
sudo csf -td 198.51.100.7 1h "uji"             # blokir 1 jam
sudo csf -ta 203.0.113.10 2h -p 22 -d in       # izinkan 2 jam hanya ke port 22
sudo csf -t                                    # lihat daftar sementara
sudo csf -tr 198.51.100.7                      # hapus dari daftar sementara
sudo csf -tf                                   # kosongkan semua entri sementara
```

IP di `csf.allow` **tetap bisa diblokir LFD**. Agar LFD mengabaikan suatu IP sepenuhnya, tambahkan ke `/etc/csf/csf.ignore`.

## LFD (Login Failure Daemon)

LFD memantau log dan memblokir IP yang gagal login berulang kali. LFD **tidak berjalan selama mode TESTING**.

```sh
sudo csf --lfd status
sudo csf --lfd start
sudo csf --lfd stop
sudo csf --lfd restart
```

Agar tidak menyala saat boot: `sudo systemctl disable --now lfd`. Untuk menyalakan lagi: `sudo systemctl enable --now lfd`.

### Notifikasi email

Semua notifikasi email **mati secara bawaan** di CSF-ID (`LF_EMAIL_ALERT`, `LF_SSH_EMAIL_ALERT`, dan setiap pengaturan berakhiran `_ALERT`). LFD tetap memblokir dan mencatat ke `/var/log/lfd.log`. Untuk menyalakan satu jenis notifikasi, ubah nilainya di `/etc/csf/csf.conf`, atur `LF_ALERT_TO`, lalu `csf -ra`.

## Profil konfigurasi

```sh
sudo csf --profile list
sudo csf --profile backup sebelum-ubah
sudo csf --profile apply protection_high
sudo csf --profile restore <nama-backup>
sudo csf --profile diff <profil> current
```

Profil bawaan ada di `/usr/local/csf/profiles/`. Buat cadangan sebelum menerapkan profil.

## Perintah tambahan CSF-ID

| Perintah | Fungsi | Halaman |
| --- | --- | --- |
| `csf --confirm` | Keluar dari mode TESTING | [Instalasi](instalasi.md) |
| `csf --sshsync [--prune]` | Samakan port SSH firewall dengan sshd | [Instalasi](instalasi.md) |
| `csf --cfonly on\|off\|update\|status` | 80/443 hanya untuk IP Cloudflare | [Cloudflare](cloudflare.md) |
| `csf --vpn openvpn\|wireguard on\|off\|status` | Izinkan lalu lintas VPN | [VPN](vpn.md) |
| `csf --ui on\|off\|status` | Aktif/nonaktifkan UI web | [UI](ui.md) |
| `csf --uiallow IP [durasi]` | Izinkan IP ke UI (sementara) | [UI](ui.md) |
| `csf --uideny IP` | Cabut izin IP ke UI | [UI](ui.md) |

> `csf --cloudflare` (bawaan upstream) adalah integrasi API akun Cloudflare dan **berbeda** dari `csf --cfonly`.
