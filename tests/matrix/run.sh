#!/bin/sh
# Dijalankan di dalam container (lihat Dockerfile). Tidak butuh kernel netfilter.
# Memeriksa: versi OS/Perl, backend iptables, kompilasi semua modul Perl,
# sintaks skrip shell, dan uji unit. Uji firewall sungguhan (csf -r) butuh VM.
set -u
fail=0
. /etc/os-release
echo "== OS: ${PRETTY_NAME}"
perl -e 'printf "== Perl: %vd\n", $^V'
iptables --version 2>&1 | sed 's/^/== /'
update-alternatives --query iptables 2>/dev/null | sed -n 's/^Value: /== iptables alternatif: /p'

# Modul ConfigServer membaca /etc/csf/csf.conf saat dimuat, jadi siapkan salinan.
mkdir -p /etc/csf /var/lib/csf /usr/local/csf/lib
[ -e /etc/csf/csf.conf ] || cp src/csf.generic.conf /etc/csf/csf.conf

echo "== Kompilasi modul Perl"
for m in src/ConfigServer/*.pm; do
  if ! perl -I src -c "$m" >/dev/null 2>&1; then echo "GAGAL: $m"; perl -I src -c "$m" 2>&1 | tail -2; fail=1; fi
done

echo "== Sintaks shell"
for f in src/install.generic.sh src/uninstall.generic.sh; do
  sh -n "$f" || { echo "GAGAL: $f"; fail=1; }
done

echo "== Uji unit (IdTools)"
prove -I src tests/module_idtools.t || fail=1

echo "== Hasil: $([ $fail = 0 ] && echo LULUS || echo GAGAL)"
exit $fail
