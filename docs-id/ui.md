# UI web

UI web CSF **mati secara bawaan**. UI berjalan lewat LFD di port sendiri (bawaan **8666**, HTTPS; port 6666 sengaja dihindari karena diblokir Chrome/Firefox dengan galat `ERR_UNSAFE_PORT`), bukan 443.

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

Lalu buka `https://IP-SERVER:8666`. Peramban akan memperingatkan sertifikat self-signed; itu wajar.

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

- Whitelist IP kurang aman bila IP Anda dinamis atau dipakai bersama banyak orang (misalnya NAT operator seluler). VPN atau SSH tunnel (`ssh -L 8666:127.0.0.1:8666 server`) lebih kuat, tetapi tidak wajib.
- Jangan biarkan UI menyala terus-menerus di server publik.
- Semua yang bisa dilakukan lewat UI bisa dilakukan lewat CLI; UI hanya kenyamanan.

## Melihat alamat dan kredensial

`csf --ui on` dan `csf --ui status` (saat UI aktif) mencetak alamat lengkap, pengguna, dan password:

```
UI: AKTIF di port 8666 (HTTPS)
  URL      : https://203.0.113.9:8666/
  Pengguna : csfadmin
  Password : ...
Port 8666 tertutup untuk semua IP sampai Anda mengizinkan IP tertentu:
  csf --uiallow IP-ANDA 1h
```

Alamat server diambil dari rute lokal (tanpa menghubungi layanan luar). Jika server berada di belakang NAT, gunakan IP publiknya. Password tersimpan di `/etc/csf/csf.conf` (mode 0600) sehingga `status` hanya berguna bagi root.

Jika `UI_PORT` di server lama masih 6666 (atau port lain yang diblokir peramban), `csf --ui status` memperingatkannya dan `csf --ui on` memindahkannya ke 8666 otomatis (password baru dibuat).

## Dua lapis daftar izin

UI punya dua lapis pembatasan IP, dan keduanya harus mengizinkan IP Anda:

1. **Firewall:** port UI tertutup untuk semua IP kecuali yang diizinkan sementara (`csf -ta`).
2. **LFD (`UI_ALLOW = "1"`, bawaan):** UI hanya melayani IP yang tercantum di `/etc/csf/ui/ui.allow`. IP lain langsung diputus, dan peramban menampilkan `ERR_CONNECTION_RESET` walaupun firewall terbuka.

`csf --uiallow IP [durasi]` mengisi kedua lapis sekaligus (entri di `ui.allow` ditandai `# csf-id exp=...` dan dibersihkan saat kedaluwarsa atau lewat `csf --uideny IP`). Entri yang Anda tulis sendiri di `ui.allow` tidak diubah. Mulai 16.04+id3; pada versi sebelumnya tambahkan IP secara manual: `echo IP-ANDA >> /etc/csf/ui/ui.allow` (dibaca setiap koneksi, tidak perlu restart).

Bila `ERR_CONNECTION_RESET` tetap muncul, lihat alasannya di `/var/log/lfd.log` (cari baris `[UI] Client IP`).
