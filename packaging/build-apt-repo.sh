#!/bin/sh
# Membuat repo apt "flat" dari dist/*.deb, ditandatangani dengan kunci GPG Anda.
#   GPG_KEY_ID=ABCD1234... sh packaging/build-apt-repo.sh
# Hasil: apt-repo/ (unggah ke GitHub Pages atau web server statis).
# Butuh: apt-ftparchive (paket apt-utils) dan gpg.
#
# Kunci penandatangan dibuat dan dijaga PENGELOLA repo. Jangan menaruh kunci
# privat di repo git. Kunci publik dibagikan sebagai csf-id.gpg.
set -eu
cd "$(dirname "$0")/.."

: "${GPG_KEY_ID:?Set GPG_KEY_ID ke ID kunci penandatangan}"
command -v apt-ftparchive >/dev/null || { echo "apt-ftparchive tidak ada (apt-get install apt-utils)"; exit 2; }
ls dist/*.deb >/dev/null 2>&1 || { echo "Tidak ada dist/*.deb; jalankan packaging/build-deb.sh dulu"; exit 2; }

rm -rf apt-repo
mkdir -p apt-repo
cp dist/*.deb apt-repo/
cd apt-repo

apt-ftparchive packages . > Packages
gzip -9nk Packages
apt-ftparchive release . > Release
gpg --batch --yes --local-user "$GPG_KEY_ID" --armor --detach-sign -o Release.gpg Release
gpg --batch --yes --local-user "$GPG_KEY_ID" --clearsign -o InRelease Release
gpg --export "$GPG_KEY_ID" > csf-id.gpg

cat <<EOT
Repo dibuat di apt-repo/. Pengguna memasangnya dengan:

  curl -fsSL https://URL-ANDA/csf-id.gpg | sudo tee /usr/share/keyrings/csf-id.gpg >/dev/null
  echo "deb [signed-by=/usr/share/keyrings/csf-id.gpg] https://URL-ANDA/ ./" | sudo tee /etc/apt/sources.list.d/csf-id.list
  sudo apt update && sudo apt install csf-id
EOT
