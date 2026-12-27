# Pemulihan bila terkunci

## Pencegahan

1. Selalu buka **sesi SSH kedua** sebelum mengubah firewall.
2. Biarkan **mode TESTING** aktif sampai Anda memastikan akses. Firewall otomatis dilepas dalam beberapa menit.
3. Jalankan `csf --confirm` hanya setelah sesi kedua berhasil masuk.
4. Setelah mengganti port SSH, biarkan `csf --sshsync` membuka port baru **sebelum** merestart `sshd`. Unit `csf-sshsync.path` melakukannya otomatis. Uji port baru di sesi baru sebelum menutup sesi lama dan sebelum `--prune`.

## Jika sudah terkunci

### Masih di mode TESTING
Tunggu beberapa menit (`TESTING_INTERVAL`, bawaan 5). Firewall dilepas otomatis; masuk lalu perbaiki.

### Sudah `--confirm`, SSH tertutup
Masuk lewat konsol penyedia (VNC/serial/rescue mode), lalu:

```sh
sudo csf -x          # nonaktifkan csf dan LFD sepenuhnya
# atau
sudo csf -f          # kosongkan aturan (LFD dapat menyalakannya lagi)
```

Pastikan port SSH Anda ada di `TCP_IN`:

```sh
sudo grep '^TCP_IN' /etc/csf/csf.conf
sudo csf --sshsync
sudo csf -e          # aktifkan lagi bila tadi memakai -x
```

### Terblokir LFD
Dari konsol penyedia:

```sh
sudo csf -dr IP-ANDA     # buka blokir
sudo csf -tr IP-ANDA     # hapus dari blokir sementara
sudo csf -a IP-ANDA      # izinkan permanen (tetap dapat diblokir LFD; pakai /etc/csf/csf.ignore agar diabaikan)
```

### Berkas konfigurasi rusak
Setiap perintah CSF-ID yang mengubah `csf.conf` menyimpan salinan keadaan **sebelum** perintah itu ke `/etc/csf/csf.conf.bak-idtools` (hanya satu generasi: perintah berikutnya menimpanya). `csf.allow` juga disalin ke `csf.allow.bak-idtools` oleh `--cfonly`. Pulihkan:

```sh
sudo cp /etc/csf/csf.conf.bak-idtools /etc/csf/csf.conf
sudo csf -r
```

Profil: `csf --profile list` lalu `csf --profile restore <backup>`.

## Mengembalikan UFW

```sh
sudo csf -x
sudo ufw enable
```

Cadangan aturan UFW dari installer ada di `/root/ufw-backup-*.tar.gz`. Jangan jalankan UFW dan CSF bersamaan.

## Cloudflare-only membuat situs tidak bisa dibuka

```sh
sudo csf --cfonly off
```
