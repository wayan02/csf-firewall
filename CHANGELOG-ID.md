# Changelog CSF-ID

## 16.04+id3
- Perbaikan: `csf --update --force` pada versi yang sama tidak memasang apa pun karena apt menganggapnya sudah terbaru; sekarang memakai `--reinstall`.
- Perbaikan: `csf-wg install` dan `csf-wg uninstall` macet selamanya (deadlock): `csf-wg` memegang kunci CSF-ID lalu menjalankan `csf --vpn` yang meminta kunci yang sama. Sekarang anak diberi tahu bahwa kunci sudah dipegang. Tes memakai `csf` palsu yang benar-benar meminta kunci.
- Perbaikan: UI rusak (tombol tema, ikon, dan spinner macet) karena file JavaScript dikirim sebagai `text/plain` sementara header `nosniff` membuat peramban menolak menjalankannya. Sekarang `application/javascript`. Panggilan ke Google Fonts dihapus.
- Perbaikan: UI tidak lagi menggantung ("muter-muter") pada halaman yang lama, mis. "Check Server Security". Batas 10 detik di awal koneksi sebelumnya ikut membunuh proses halaman; sekarang setelah sesi sah batasnya 600 detik.
- Perbaikan: `csf --ui on` mencetak URL, pengguna, dan password paling akhir, setelah keluaran `csf -r` yang panjang, sehingga tidak terdorong keluar layar.
- Perbaikan: peringatan binary SENDMAIL tidak lagi muncul bila semua notifikasi email mati; paket `.deb` kini bergantung pada `unzip`.
- Perbaikan: tampilan ponsel (tidak ada lagi geser horizontal; kolom input Quick Actions muat). Panel Upgrade menjelaskan `csf --update` alih-alih pesan galat ke server ConfigServer.
- Perbaikan: `csf --uiallow` kini juga mengisi `/etc/csf/ui/ui.allow` (daftar izin LFD, `UI_ALLOW`); sebelumnya firewall terbuka tetapi UI memutus koneksi (`ERR_CONNECTION_RESET`). `csf --uideny` menghapus entri itu.

## 16.04+id2
- Baru: `csf-wg` untuk memasang dan mengelola server WireGuard (install, add/del pengguna, start/stop, kode QR). Endpoint klien otomatis memakai IP VPS.
- Baru: `csf --update [--check] [--yes]` untuk memperbarui dari GitHub Release (cadangan `/etc/csf`, verifikasi SHA256, `apt-get install`, terapkan). `csf -c` memeriksa rilis terbaru. Hanya berjalan manual.
- Perbaikan: port bawaan UI dipindah dari 6666 ke 8666 karena Chrome/Firefox memblokir 6666 (`ERR_UNSAFE_PORT`). `csf --ui on` memindahkan port yang diblokir; `csf --ui on` dan `csf --ui status` mencetak URL, pengguna, dan password.
- Perbaikan: installer hanya mengaktifkan IPv6 pada pemasangan baru, tidak mengubah konfigurasi saat pembaruan.
- Perbaikan: kegagalan `csf -r` pada perintah CSF-ID kini menghasilkan galat (sebelumnya hanya dicetak); `csf --confirm` mengembalikan TESTING bila restart gagal; aturan VPN idempoten; validator memakai `\z`.
- Versi lengkap dicatat di `/etc/csf/csfid-version.txt` (mis. `16.04+id2`) dan dibaca oleh `csf --update`.
- Tes: `module_idtools.t`, `module_wgtools.t`, `module_update.t` (224 tes).

## 16.04+id1
Rilis pertama fork. Dasar: Aetherinox/csf-firewall 16.04.

- Keamanan: pembaruan otomatis dimatikan; server update diarahkan ke host `.invalid`; cron cek versi tidak dipasang.
- Keamanan: kunci privat TLS UI yang ikut di repo dihapus; `csf --ui on` membuat sertifikat unik dan password acak.
- Default: notifikasi email semua mati; port masuk hanya 22, 80, 443; `AUTO_UPDATES=0`.
- Installer: deteksi dan nonaktifkan UFW (sekarang dan saat boot) dengan cadangan; aktifkan IPv6 bila tersedia; jalankan `csf --sshsync`.
- Perintah baru: `--confirm`, `--ui`, `--uiallow`, `--uideny`, `--cfonly`, `--sshsync`, `--vpn`.
- Unit systemd baru: `csf-sshsync.path`, `csf-cfupdate.timer`.
- UI: semua tautan, iklan, tombol sponsor, dan pengecekan lisensi upstream dihapus.
- Audit keamanan internal (docs-id/keamanan.md): TLS 1.2+, cookie `HttpOnly`/`SameSite`, header keamanan, token dari urandom, perbandingan kredensial waktu-konstan, escape XSS, `csf.conf` mode 0600, kunci privat di repo dihapus, `flock` pada perintah CSF-ID.
- Sinkron port SSH juga berjalan setelah ssh/sshd berhasil start (drop-in `ExecStartPost`).
- Dokumentasi Bahasa Indonesia di `docs-id/`.
- Paket `.deb` lewat `packaging/build-deb.sh`; workflow `release.yml` menerbitkannya ke GitHub Release saat tag `vX-idN` di-push.

Pengujian: tes unit (`tests/module_idtools.t`), CI kompilasi di Ubuntu 22.04/24.04/26.04 dan Debian 12/13, serta uji manual oleh maintainer di kelima OS tersebut (27 Des 2026). Belum ada audit keamanan independen.
