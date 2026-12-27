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

# Modul ConfigServer membaca konfigurasi dan berkas data saat dimuat (sebelum
# fungsi apa pun dipanggil), jadi siapkan lingkungan minimal seperti hasil instalasi.
mkdir -p /etc/csf /var/lib/csf /usr/local/csf/lib /usr/local/csf/bin /usr/local/csf/tpl
cp src/csf.generic.conf /etc/csf/csf.conf
cp src/version.txt /etc/csf/version.txt
cp src/*.txt src/csf.rbls src/csf.div src/csf.help /usr/local/csf/lib/ 2>/dev/null || true
# Path biner berbeda antar OS (/sbin vs /usr/sbin); arahkan ke yang ada.
for pair in IPTABLES:iptables IP6TABLES:ip6tables IPSET:ipset SYSTEMCTL:systemctl; do
  key=${pair%%:*}; bin=${pair#*:}
  path=$(command -v "$bin" 2>/dev/null || true)
  [ -n "$path" ] && sed -i "s|^$key = .*|$key = \"$path\"|" /etc/csf/csf.conf
done

echo "== Berkas data di /usr/local/csf/lib: $(ls /usr/local/csf/lib 2>/dev/null | wc -l) berkas; sanity.txt: $(ls /usr/local/csf/lib/sanity.txt 2>&1)"
echo "== Kompilasi modul Perl"
for m in src/ConfigServer/*.pm; do
  if ! out=$(perl -I src -c "$m" 2>&1); then
    echo "GAGAL: $m"
    echo "$out" | head -8 | sed 's/^/    /'      # pesan akar ada di baris pertama
    fail=1
  fi
done

echo "== Sintaks shell"
for f in src/install.generic.sh src/uninstall.generic.sh; do
  sh -n "$f" || { echo "GAGAL: $f"; fail=1; }
done

echo "== Uji unit (IdTools)"
prove -I src tests/module_idtools.t tests/module_wgtools.t tests/module_update.t || fail=1

echo "== Hasil: $([ $fail = 0 ] && echo LULUS || echo GAGAL)"
exit $fail
