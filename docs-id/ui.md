# UI web

UI web CSF **mati secara bawaan**. UI berjalan lewat LFD di port sendiri (bawaan **6666**, HTTPS), bukan 443.

> Kode UI (CGI Perl) belum diaudit di CSF-ID. Selama itu, aktifkan hanya bila perlu, dan matikan setelah selesai.

## Mengaktifkan

```sh
sudo csf --ui on
```

- Membuat sertifikat TLS **baru** di `/etc/csf/ui/` (bukan kunci bawaan paket).
- Membuat password acak 24 karakter dan menampilkannya **sekali**. Pengguna: `csfadmin`.
- Memastikan port UI tidak ada di daftar port terbuka.
- Merestart csf dan LFD.

Port UI masih **tertutup**. Izinkan IP Anda:

```sh
sudo csf --uiallow 203.0.113.10        # 1 jam (bawaan)
sudo csf --uiallow 203.0.113.10 30m    # 30 menit
sudo csf --uiallow 203.0.113.10 1d     # 1 hari (maksimum 30 hari)
```

Lalu buka `https://IP-SERVER:6666`. Peramban akan memperingatkan sertifikat self-signed; itu wajar.

Izin bersifat **sementara** dan berakhir otomatis. Untuk mencabut lebih awal:

```sh
sudo csf --uideny 203.0.113.10
```

## Mematikan

```sh
sudo csf --ui off
```

UI dinonaktifkan, password diganti dengan nilai acak baru, dan tetap mati setelah reboot.

## Pengamanan bawaan

- HTTPS saja, TLS 1.2 atau lebih baru; sandi lemah (RC4, 3DES, MD5) dimatikan.
- Cookie sesi: `Secure; HttpOnly; SameSite=Strict`. Token sesi dan cookie dibuat dari `/dev/urandom`.
- Header respons: `X-Frame-Options`, `X-Content-Type-Options`, `Referrer-Policy: no-referrer` (ID sesi ada di URL), `Cache-Control: no-store`.
- Perbandingan username/password dibuat tanpa bocor waktu.

- Port UI hanya terbuka untuk IP yang di-allow, dan hanya sementara.
- Login gagal berulang memblokir IP (`UI_RETRY` dan `UI_BAN` di `csf.conf`).
- Tanpa kredensial bawaan.

## Peringatan

- **Port UI hanya tertutup selama firewall aktif.** Saat mode TESTING (firewall dilepas berkala) atau setelah `csf -f`, UI terdengar di semua interface sampai firewall dinyalakan lagi. Jalankan `csf --confirm` sebelum mengaktifkan UI.
- Sertifikat dibuat berlaku 825 hari. Jika kedaluwarsa, jalankan `csf --ui on` lagi (membuat sertifikat dan password baru).

- Whitelist IP kurang aman bila IP Anda dinamis atau dipakai bersama banyak orang (misalnya NAT operator seluler). VPN atau SSH tunnel (`ssh -L 6666:127.0.0.1:6666 server`) lebih kuat, tetapi tidak wajib.
- Jangan biarkan UI menyala terus-menerus di server publik.
- Semua yang bisa dilakukan lewat UI bisa dilakukan lewat CLI; UI hanya kenyamanan.
