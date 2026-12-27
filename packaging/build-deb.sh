#!/bin/sh
# Membangun paket .deb CSF-ID. Hanya butuh dpkg-deb.
#   sh packaging/build-deb.sh            -> dist/csf-id_<versi>_all.deb
#   PKG_REVISION=2 sh packaging/build-deb.sh
#   MAINTAINER="Nama <email>" sh packaging/build-deb.sh
set -eu
cd "$(dirname "$0")/.."
ROOT=$(pwd)

UPSTREAM_VER=$(grep -v '^[[:space:]]*$' src/version.txt | head -n1 | tr -d '[:space:]')
# revisi CSF-ID dibaca dari src/csfid-revision.txt (satu sumber kebenaran, ikut terpasang ke server)
PKG_REVISION=${PKG_REVISION:-$(grep -v '^[[:space:]]*$' src/csfid-revision.txt | head -n1 | tr -d '[:space:]')}
VERSION="${UPSTREAM_VER}+id${PKG_REVISION}"
MAINTAINER=${MAINTAINER:-wayan02 <admin@wayan.web.id>}
OUT="dist/csf-id_${VERSION}_all.deb"

STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT INT TERM

install -d "$STAGE/DEBIAN" "$STAGE/usr/share/csf-id" "$STAGE/usr/share/doc/csf-id"
cp -a src "$STAGE/usr/share/csf-id/src"
cp -a docs-id "$STAGE/usr/share/doc/csf-id/docs-id"
cp LICENSE.md CHANGELOG-ID.md "$STAGE/usr/share/doc/csf-id/"
find "$STAGE" -name '.git*' -prune -exec rm -rf {} +

cat > "$STAGE/usr/share/doc/csf-id/copyright" <<'EOT'
CSF-ID adalah fork dari ConfigServer Security & Firewall (CSF).

Copyright (C) 2006-2025 Jonathan Michaelson
Copyright (C) 2006-2025 Way to the Web Ltd.
Copyright (C) 2025-2026 Aetherinox dan kontributor csf-firewall
Copyright (C) 2026 kontributor CSF-ID

Lisensi: GNU General Public License, versi 3 atau yang lebih baru.
Teks lengkap: /usr/share/common-licenses/GPL-3 dan LICENSE.md.
EOT

{
  echo "csf-id (${VERSION}) stable; urgency=medium"
  echo
  echo "  * Rilis CSF-ID ${VERSION}. Lihat CHANGELOG-ID.md di /usr/share/doc/csf-id/."
  echo
  echo " -- ${MAINTAINER}  $(date -R)"
} | gzip -9n > "$STAGE/usr/share/doc/csf-id/changelog.gz"

cat > "$STAGE/DEBIAN/control" <<EOT
Package: csf-id
Version: ${VERSION}
Section: net
Priority: optional
Architecture: all
Maintainer: ${MAINTAINER}
Depends: perl, iptables, ipset, iproute2, curl, openssl, ca-certificates, libwww-perl, libio-socket-ssl-perl, unzip
Recommends: libio-socket-inet6-perl, libnet-libidn-perl, libsocket6-perl
Homepage: https://github.com/wayan02/csf-firewall
Description: Firewall berbasis iptables dengan LFD (fork CSF untuk Ubuntu/Debian)
 CSF-ID adalah fork komunitas ConfigServer Security & Firewall dengan LFD
 (Login Failure Daemon). Dukungan Ubuntu 22.04/24.04/26.04 dan Debian 12/13,
 OpenVPN/WireGuard, mode "hanya Cloudflare", dan UI web opsional.
 .
 PERHATIAN: paket ini menonaktifkan UFW. Cadangan aturan UFW disimpan di
 /root/ufw-backup-*.tar.gz. CSF mulai dalam mode TESTING; jalankan
 "csf --confirm" setelah memastikan SSH masih dapat masuk.
EOT

install -m 0755 packaging/deb/postinst "$STAGE/DEBIAN/postinst"
install -m 0755 packaging/deb/prerm    "$STAGE/DEBIAN/prerm"

find "$STAGE" -type d -exec chmod 0755 {} +
mkdir -p dist
dpkg-deb --root-owner-group -Zxz -b "$STAGE" "$OUT"
echo "Dibuat: $OUT"
dpkg-deb -I "$OUT" | sed -n '1,12p'
