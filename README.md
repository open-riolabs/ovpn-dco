# openvpn-server-dco

Docker image of **OpenVPN 2.7 with DCO (Data Channel Offload)**, based on
[`d3vilh/openvpn-server`](https://github.com/d3vilh/openvpn-server) and compatible with
[`d3vilh/openvpn-ui`](https://github.com/d3vilh/openvpn-ui).

With DCO, data-channel encryption runs in the kernel (`ovpn` module) instead of the
single-threaded `openvpn` process: much higher throughput and much lower CPU usage.

## Host requirements

| Requirement | Check |
|---|---|
| Linux >= 6.16 (ships the `ovpn` module) | `uname -r` · `modinfo ovpn` |
| CPU with AES-NI | `grep -c aes /proc/cpuinfo` (> 0) |
| Docker + compose plugin | `docker compose version` |

Older kernels: use the module from
[ovpn-backports](https://github.com/OpenVPN/ovpn-backports).

## 1. Load the module at boot

```bash
echo ovpn | sudo tee /etc/modules-load.d/ovpn.conf
sudo modprobe ovpn
lsmod | grep ovpn
```

## 2. Image

**From GHCR:**
```bash
docker pull ghcr.io/open-riolabs/openvpn-server-dco:2.7.0
```

**Local build:**
```bash
docker build -t openvpn-server-dco:2.7.0 .
docker build --build-arg OVPN_VERSION=2.7.1 -t openvpn-server-dco:2.7.1 .
```
The build fails on purpose if `openvpn --version` does not report `[DCO]`.

## 3. Compose

See [`docker-compose.example.yaml`](docker-compose.example.yaml). Compared to the original
stack only the image of the `openvpn` service changes. `cap_add: NET_ADMIN` is required.

## 4. DCO-compatible server.conf

```
topology subnet
data-ciphers AES-256-GCM:AES-128-GCM:CHACHA20-POLY1305
# DO NOT use: comp-lzo, compress, fragment, non-AEAD ciphers (e.g. AES-256-CBC)
```
Quick check:
```bash
grep -nE '^(cipher|data-ciphers|comp|compress|fragment|topology)' /path/server.conf
```

## 5. Verify

```bash
docker compose up -d openvpn
docker logs openvpn 2>&1 | grep -iE 'dco|OpenVPN 2\.'
docker exec openvpn ip -d link show tun0 | grep -i ovpn
```
- DCO active → the log shows `DCO version: ...` and `ip -d link` shows link type `ovpn`
- DCO not active → the log line `DCO disabled because ...` names the option to remove

Throughput test:
```bash
# server
docker run -d --rm --name iperf -p 5201:5201 -p 5201:5201/udp networkstatic/iperf3 -s
# client (through the VPN)
iperf3 -c <SERVER_LAN_IP> -t 20 -P 4
iperf3 -c <SERVER_LAN_IP> -t 20 -P 4 -R
docker stop iperf
```

## Rollback

```bash
sed -i 's#ghcr.io/open-riolabs/openvpn-server-dco:2.7.0#d3vilh/openvpn-server:latest#' docker-compose.yaml
docker compose up -d openvpn
```

## Clients

- OpenVPN 2.6+ clients are compatible.
- Windows: OpenVPN GUI 2.6+/2.7 and OpenVPN Connect use the `ovpn-dco-win` driver.
- The `.ovpn` profile must not contain `compress`, `comp-lzo` or `fragment`.

## CI

`.github/workflows/build.yml` builds `linux/amd64` and `linux/arm64` and publishes to
`ghcr.io/<owner>/openvpn-server-dco` on every push to `master`, on `v*` tags, manually
(with a selectable OpenVPN version) and every Monday to pick up base image updates.
The `latest` tag is only published from `master`.
