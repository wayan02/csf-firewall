# Cloudflare: hanya izinkan IP Cloudflare

Jika situs Anda berada di belakang Cloudflare, origin server sebaiknya hanya menerima 80/443 dari IP Cloudflare. Dengan begitu penyerang tidak bisa melewati Cloudflare dengan mengakses IP server langsung.

## Mengaktifkan

```sh
sudo csf --cfonly on
```

Yang terjadi:

1. Daftar IP diunduh dari `https://www.cloudflare.com/ips-v4` dan `ips-v6`, divalidasi ketat (satu baris tidak valid membatalkan seluruh daftar), lalu disimpan sebagai cache di `/var/lib/csf/cloudflare-ips.cache`.
2. Port 80 dan 443 dihapus dari `TCP_IN` dan `UDP_IN` (serta versi IPv6-nya). Nilai awal disimpan agar bisa dikembalikan.
3. Aturan `tcp|in|d=80|s=<CIDR>` dan `tcp|in|d=443|s=<CIDR>` ditulis ke `/etc/csf/csf.allow` di antara penanda `# BEGIN csf-cfonly` dan `# END csf-cfonly`. Entri lain di file itu tidak disentuh.
4. csf direstart.

Bila unduhan gagal, cache lama dipakai. Bila cache juga tidak ada, tidak ada yang diubah.

## Memperbarui, memeriksa, mematikan

```sh
sudo csf --cfonly status
sudo csf --cfonly update     # unduh ulang daftar IP
sudo csf --cfonly off        # buka kembali 80/443 untuk semua
```

Timer `csf-cfupdate.timer` menjalankan `update` setiap hari. Bila `--cfonly` tidak aktif, timer tidak mengubah apa pun. Cek jadwal: `systemctl list-timers csf-cfupdate.timer`.

## Catatan penting

- **Akses langsung ke IP server lewat 80/443 akan gagal.** Itu tujuannya, tetapi uji dulu dari luar: situs harus tetap terbuka lewat domain Cloudflare.
- Pastikan DNS record berstatus *proxied* (awan oranye). Record "DNS only" mengarah langsung ke server dan akan terblokir.
- Layanan lain di port 80/443 (misalnya validasi Let's Encrypt `HTTP-01`) juga terblokir untuk non-Cloudflare. Pakai validasi `DNS-01`, atau jalankan `--cfonly off` sementara.
- Jika memakai Cloudflare Tunnel, Anda tidak butuh port 80/443 terbuka sama sekali.
- Port selain 80/443 tidak terpengaruh.
- IP Cloudflare yang ditambahkan ke `csf.allow` tetap bisa diblokir LFD jika dianggap menyerang (lihat [perintah](perintah.md)). Tambahkan ke `csf.ignore` bila perlu.
