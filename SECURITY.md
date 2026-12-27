# Kebijakan keamanan

## Melaporkan kerentanan

Jangan membuka issue publik. Gunakan **GitHub private vulnerability reporting**:
<https://github.com/wayan02/csf-firewall/security/advisories/new>

Sertakan versi (`csf -v`), OS, langkah mereproduksi, dan dampaknya. Ini proyek sukarela tanpa SLA; laporan ditanggapi sebisanya.

## Cakupan

Kode di repo ini, paket `.deb`, dan skrip pemasangan. Kerentanan di sistem operasi, kernel, atau di upstream (Aetherinox/csf-firewall) sebaiknya dilaporkan ke pihak masing-masing.

## Hasil audit internal

Ringkasan temuan dan perbaikan ada di [docs-id/keamanan.md](docs-id/keamanan.md). Audit itu dikerjakan sendiri oleh pengelola dengan bantuan alat otomatis. **Bukan audit independen**, dan UI web belum ditinjau menyeluruh.
