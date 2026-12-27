# Instalasi

## Sebelum mulai

- Anda butuh akses root dan sesi SSH **cadangan** (buka dua terminal).
- Jika memakai UFW, installer akan **mematikannya**. Aturan UFW dicadangkan ke `/root/ufw-backup-<tanggal>.tar.gz` dan daftar aturannya dicetak. Port aplikasi yang dibuka lewat UFW **tidak otomatis disalin**; buka ulang dengan `csf -ap` (lihat [perintah](perintah.md)).
- Semua port selain 22, 80, 443 tertutup secara bawaan.

## Dependensi

```sh
sudo apt-get update
sudo apt-get install -y git perl iptables ipset iproute2 curl openssl ca-certificates \
  libwww-perl libio-socket-ssl-perl libio-socket-inet6-perl \
  libnet-libidn-perl libsocket6-perl
```

Nama paket Perl dapat berbeda antar rilis (terutama Debian 13 dan Ubuntu 26.04). Jika ada yang tidak ditemukan, pasang sisanya dan laporkan di issue.

## Pasang dari sumber (cara utama)

```sh
git clone https://github.com/wayan02/csf-firewall.git
cd csf-firewall/src
sudo sh install.sh
```

## Pasang dari paket .deb (GitHub Release)

```sh
wget https://github.com/wayan02/csf-firewall/releases/latest/download/csf-id_all.deb
wget https://github.com/wayan02/csf-firewall/releases/latest/download/SHA256SUMS
sha256sum -c --ignore-missing SHA256SUMS     # harus menampilkan: csf-id_all.deb: OK
sudo apt install ./csf-id_all.deb
```

`apt` memasang dependensi otomatis. Paket menjalankan installer yang sama (`postinst`), jadi UFW juga dinonaktifkan dan CSF mulai dalam mode TESTING.

Batasan:
- Ini pemasangan dari **berkas lokal**. Belum ada repo apt, jadi `apt update && apt upgrade` tidak memperbarui paket ini. Untuk memperbarui, unduh rilis baru dan jalankan `sudo apt install ./csf-id_all.deb` lagi.
- Mencopot dengan `sudo apt remove csf-id` menyimpan cadangan `/etc/csf` ke `/root/csf-etc-backup-*.tar.gz`, lalu menghapus CSF. Server menjadi tanpa firewall CSF dan UFW tidak diaktifkan kembali.
- Bangun sendiri dari sumber: `git clone ...`, lalu `sh packaging/build-deb.sh` dan `sudo apt install ./dist/csf-id_*_all.deb`.

## Setelah terpasang: mode TESTING

CSF mulai dalam **mode TESTING**. Firewall otomatis dilepas dalam beberapa menit (`TESTING_INTERVAL`, bawaan 5 menit) supaya Anda tidak terkunci bila ada salah konfigurasi. LFD tidak berjalan selama mode ini aktif.

1. Pastikan port SSH Anda terbuka: `sudo csf -l | grep dpt` (atau lihat `TCP_IN` di `/etc/csf/csf.conf`).
2. Buka **sesi SSH baru** dan pastikan masih bisa masuk.
3. Jika berhasil, keluar dari mode TESTING:

```sh
sudo csf --confirm
```

Perintah ini mengatur `TESTING = "0"`, lalu menjalankan ulang csf dan LFD.

## Port SSH: kapan firewall ikut terbuka

Jika port SSH diubah, firewall membuka port baru dalam **dua kesempatan**:

1. **Saat `sshd_config` (atau `sshd_config.d/`, atau drop-in `ssh.socket`) disimpan.** Unit `csf-sshsync.path` memantau file itu dan menjalankan `csf --sshsync`. Port baru dibuka **sebelum** Anda merestart `sshd`, jadi tidak ada celah terkunci. Ini terjadi bahkan bila restart `sshd` nanti gagal.
2. **Setiap kali `ssh`/`sshd` berhasil start atau restart.** Drop-in `ExecStartPost` menjalankan `csf --sshsync` sesudah sshd siap, sehingga port yang benar-benar didengarkan (termasuk dari opsi yang tidak ada di `sshd_config`) ikut dibuka.

Yang **tidak** dilakukan: port lama tidak dihapus otomatis. Itu disengaja, supaya sesi lama dan rollback tetap bisa masuk.

```sh
sudo csf --sshsync            # jalankan manual: tambah port SSH yang terdeteksi
sudo csf --sshsync --prune    # hapus port SSH lama (kecuali 22) setelah port baru terbukti bekerja
```

Batasan: deteksi bergantung pada systemd. Bila `sshd` dijalankan di luar systemd, jalankan `csf --sshsync` sendiri. Ini belum diuji di Ubuntu/Debian sungguhan; tetap buka sesi SSH kedua saat mengganti port.

## Mencopot pemasangan

Pencopotan menjalankan `csf -f` (firewall dilepas) dan **menghapus `/etc/csf`**. Cadangkan dulu bila perlu:

```sh
sudo tar -czf ~/csf-etc-backup.tar.gz /etc/csf
sudo sh /etc/csf/uninstall.sh
```

UFW tidak diaktifkan kembali. Aktifkan sendiri bila perlu: `sudo ufw enable`.
