# OpenVPN 2.7 con Data Channel Offload (modulo kernel "ovpn", Linux >= 6.16)
# Basata su d3vilh/openvpn-server: entrypoint e layout compatibili con openvpn-ui.
ARG BASE_IMAGE=d3vilh/openvpn-server:latest
FROM ${BASE_IMAGE}

ARG OVPN_VERSION=2.7.0

LABEL org.opencontainers.image.title="openvpn-server-dco" \
      org.opencontainers.image.description="d3vilh/openvpn-server con OpenVPN ${OVPN_VERSION} compilato con DCO" \
      org.opencontainers.image.licenses="GPL-2.0"

RUN apk add --no-cache libnl3 libcap-ng lz4-libs lzo openssl \
 && apk add --no-cache --virtual .build build-base linux-headers pkgconf curl \
      openssl-dev lz4-dev lzo-dev libnl3-dev libcap-ng-dev \
 && curl -fsSL "https://swupdate.openvpn.org/community/releases/openvpn-${OVPN_VERSION}.tar.gz" | tar xz -C /tmp \
 && cd "/tmp/openvpn-${OVPN_VERSION}" \
 && ./configure --prefix=/usr --sysconfdir=/etc --enable-dco \
      --disable-plugin-auth-pam --disable-unit-tests \
 && make -j"$(nproc)" \
 && make install-strip \
 && cd / && rm -rf /tmp/openvpn-* \
 && apk del .build \
 && openvpn --version | head -1 \
 && openvpn --version | head -1 | grep -q '\[DCO\]' || (echo 'ERRORE: build senza DCO' && exit 1)
