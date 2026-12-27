# Dokumentasi CSF-ID (Bahasa Indonesia)

CSF-ID adalah fork komunitas ConfigServer Security & Firewall (CSF) yang disesuaikan untuk Ubuntu dan Debian modern, dengan konfigurasi bawaan yang lebih aman dan tambahan perintah.

> **Status:** proyek ini diuji manual oleh maintainer di semua OS target, tetapi belum diaudit pihak independen. Lihat [Status pengujian](#status-pengujian) sebelum memakainya di server produksi.

## Daftar isi

1. [Instalasi dan pemasangan pertama](instalasi.md)
2. [Panduan perintah `csf`](perintah.md): port, IP, LFD, profil
3. [Cloudflare: hanya izinkan IP Cloudflare](cloudflare.md)
4. [OpenVPN dan WireGuard](vpn.md)
5. [UI web](ui.md)
6. [Pemulihan bila terkunci](pemulihan.md)

## Yang berbeda dari CSF asli

- Pembaruan otomatis **dimatikan**. Tidak ada koneksi ke server pihak ketiga untuk mengunduh kode.
- Notifikasi email **dimatikan** secara bawaan. LFD tetap bekerja.
- Port terbuka bawaan hanya 22, 80, 443.
- Installer mendeteksi dan menonaktifkan **UFW** (sekarang dan saat boot).
- Port SSH dideteksi otomatis dan dipantau saat berubah.
- Perintah baru: `--confirm`, `--ui`, `--uiallow`, `--uideny`, `--cfonly`, `--sshsync`, `--vpn`.
- Sertifikat TLS UI dibuat unik per server; tidak ada password bawaan.

## Sistem yang dituju

Ubuntu 22.04, 24.04, 26.04 dan Debian 12, 13. Firewall memakai `iptables` (di sistem ini berupa `iptables-nft`, jadi aturan tetap berjalan di atas nftables).

## Status pengujian

Yang sudah ada: tes unit untuk logika tambahan (`tests/module_idtools.t`) dan pemeriksaan sintaks.
Uji manual: maintainer menjalankan instalasi dan penggunaan di Ubuntu 22.04, 24.04, 26.04 dan Debian 12, 13 (27 Des 2026). Tidak ada laporan uji rinci per fitur, jadi uji dahulu di server percobaan, dan **selalu buka sesi SSH kedua** sebelum mengubah firewall.
