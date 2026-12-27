# OpenVPN dan WireGuard

```sh
sudo csf --vpn openvpn on [port] [subnet]
sudo csf --vpn wireguard on [port] [subnet]
sudo csf --vpn openvpn status
sudo csf --vpn wireguard off
```

Bawaan:

| VPN | Port | Interface | Subnet |
| --- | --- | --- | --- |
| OpenVPN | 1194/udp | `tun+` | `10.8.0.0/24` |
| WireGuard | 51820/udp | `wg+` | `10.7.0.0/24` |

Sesuaikan port dan subnet dengan konfigurasi VPN Anda, misalnya `csf --vpn wireguard on 51821 10.9.0.0/24`.

## Yang dilakukan perintah ini

- Membuka port VPN di `UDP_IN` (dan `UDP6_IN`).
- Menulis blok aturan ke `/usr/local/csf/bin/csfpost.sh` (dijalankan setelah aturan csf): terima lalu lintas di interface VPN, izinkan `FORWARD`, dan NAT `MASQUERADE` untuk subnet VPN lewat interface keluar yang terdeteksi saat firewall dimulai.
- Menyalakan IP forwarding lewat `/etc/sysctl.d/99-csf-vpn.conf`.
- Merestart csf.

`off` menghapus blok dan menutup port. File sysctl dibiarkan; hapus sendiri bila tidak dibutuhkan.

## Batasan

- Hanya UDP. Untuk OpenVPN lewat TCP, tambahkan port TCP secara manual: `csf --addport TCP_IN:443` dan sesuaikan.
- NAT hanya untuk IPv4.
- Perintah ini mengatur **firewall**, bukan server VPN-nya. Instal dan konfigurasi OpenVPN/WireGuard terpisah.
- Aturan menerima **semua** lalu lintas dari interface VPN. Jika klien VPN tidak sepenuhnya dipercaya, batasi di `csfpost.sh`.
- Uji dulu di lingkungan Anda dan periksa aturan dengan `csf -l`.

## Server WireGuard lengkap: `csf-wg`

`csf --vpn wireguard` hanya mengatur firewall. Untuk memasang dan mengelola servernya (kunci, pengguna, layanan) gunakan `csf-wg`:

```bash
sudo csf-wg install [--endpoint IP|DOMAIN] [--port 51820] [--subnet 10.7.0.0/24] [--dns 1.1.1.1]
sudo csf-wg add NAMA [--split]
sudo csf-wg del NAMA
sudo csf-wg list
sudo csf-wg show NAMA
sudo csf-wg start | stop | restart | status
sudo csf-wg uninstall --yes
```

- `--endpoint` tidak wajib: bila dikosongkan, IP VPS dideteksi otomatis dari rute lokal. Isi hanya bila server di belakang NAT atau ingin memakai domain.
- Nama pengguna: huruf, angka, `_`, `-`, maksimal 32 karakter.
- Konfigurasi server: `/etc/wireguard/wg0.conf` (0600). Setiap pengguna ditandai `# csf-wg peer: NAMA`; jangan hapus penanda itu dan jangan mengubah blok peer dengan tangan.
- File klien: `/etc/wireguard/csf-wg-clients/NAMA.conf` (0600, berisi kunci privat klien). Kunci privat klien tidak pernah ditulis ke konfigurasi server.
- Subnet bisa dipakai prefix /16 sampai /29. Alamat server adalah `.1`; klien mulai dari `.2` dan alamat yang dibebaskan dipakai ulang.
- Perubahan pengguna diterapkan ke antarmuka yang sedang berjalan lewat `wg syncconf` tanpa memutus pengguna lain. Jika langkah itu gagal, konfigurasi tersimpan dan `csf-wg restart` menerapkannya.
- `uninstall --yes` membuat cadangan `/root/wireguard-backup-*.tar.gz`, menghentikan layanan, mencabut aturan firewall, dan menghapus konfigurasi. Paket `wireguard-tools` tidak dihapus.

Batasan: belum ada pembatasan akses per pengguna (semua lalu lintas dari `wg+` diterima), NAT hanya IPv4, dan hanya satu antarmuka (`wg0`). Perintah ini diuji dengan tes unit memakai `wg`/`systemctl` palsu; uji dulu di server percobaan.
