#!/bin/sh
# Jalankan matriks 5 OS. Perlu docker atau podman.
cd "$(dirname "$0")/../.." || exit 1
ENGINE=$(command -v docker || command -v podman) || { echo "docker/podman tidak ditemukan"; exit 2; }
rc=0
for base in ubuntu:22.04 ubuntu:24.04 ubuntu:26.04 debian:12 debian:13; do
  tag="csfid-test-$(echo "$base" | tr ':.' '--')"
  echo "######## $base"
  "$ENGINE" build -q -f tests/matrix/Dockerfile --build-arg BASE="$base" -t "$tag" . >/dev/null || { echo "build gagal: $base"; rc=1; continue; }
  "$ENGINE" run --rm "$tag" || rc=1
done
exit $rc
