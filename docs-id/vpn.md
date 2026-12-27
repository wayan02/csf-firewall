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
- Belum diuji di lingkungan nyata. Uji dulu dan periksa `csf -l`.
