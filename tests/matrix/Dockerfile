# Matriks uji OS untuk CSF-ID.
#   docker build -f tests/matrix/Dockerfile --build-arg BASE=ubuntu:24.04 -t csfid-test .
#   docker run --rm csfid-test
# BASE: ubuntu:22.04 | ubuntu:24.04 | ubuntu:26.04 | debian:12 | debian:13
ARG BASE=ubuntu:24.04
FROM ${BASE}
ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update && apt-get install -y --no-install-recommends \
      perl libwww-perl libio-socket-ssl-perl libio-socket-inet6-perl \
      libnet-libidn-perl libsocket6-perl libnet-cidr-lite-perl \
      libjson-perl libtest-simple-perl \
      iptables ipset iproute2 curl openssl ca-certificates procps \
    && rm -rf /var/lib/apt/lists/*
COPY . /csf
WORKDIR /csf
CMD ["/csf/tests/matrix/run.sh"]
