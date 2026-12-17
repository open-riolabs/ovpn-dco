# OpenVPN 2.7 with Data Channel Offload ("ovpn" kernel module, Linux >= 6.16)
# Based on d3vilh/openvpn-server: entrypoint and layout stay compatible with openvpn-ui.
ARG BASE_IMAGE=d3vilh/openvpn-server:latest
FROM ${BASE_IMAGE}

ARG OVPN_VERSION=2.7.0

LABEL org.opencontainers.image.title="openvpn-server-dco" \
      org.opencontainers.image.description="d3vilh/openvpn-server with OpenVPN ${OVPN_VERSION} built with DCO" \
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
 && apk del .build

# Fail the build on purpose if the binary was not built with DCO support.
RUN openvpn --version | head -1 \
 && if ! openvpn --version | head -1 | grep -q '\[DCO\]'; then echo 'ERROR: openvpn built without DCO' >&2; exit 1; fi
