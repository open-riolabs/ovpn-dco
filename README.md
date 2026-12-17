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
- If `server.conf` has a `log` directive, these lines go to that file, not to `docker logs`

`Cannot load certificate from URI <pki/issued/server.crt>` at startup means the file is
empty or not a valid certificate (OpenVPN 2.7 loads it through the OpenSSL store and prints
no further detail). Check it with `openssl x509 -in <file> -noout -subject -enddate`.

Throughput test:
```bash
# server
docker run -d --rm --name iperf -p 5201:5201 -p 5201:5201/udp networkstatic/iperf3 -s
# client (through the VPN)
iperf3 -c <SERVER_LAN_IP> -t 20 -P 4
iperf3 -c <SERVER_LAN_IP> -t 20 -P 4 -R
docker stop iperf
```

## Benchmark

Same server, same client machine, same path.

- **Server:** 4-core x86_64 with AES-NI, 3.4 GiB RAM, Ubuntu with kernel 7.0, UDP 1194,
  `topology subnet`, AES-256-GCM.
- **Client:** Windows laptop on Wi-Fi 6E (900–950 Mbit/s without VPN), on the WAN side of
  the router, OpenVPN Connect.
- **Test:** `iperf3 -c <SERVER_LAN_IP> -t 20 -P 4` (upload) and the same with `-R`
  (download), through the tunnel to `networkstatic/iperf3` running on the server host.

| Setup | Upload (client → server) | Download (server → client) | Server CPU (4 cores) |
|---|---|---|---|
| `d3vilh/openvpn-server` (no DCO), client without DCO | 138 Mbit/s | 126 Mbit/s | `openvpn` ~39% of one core, ~10% total |
| `openvpn-server-dco` 2.7.0, client with DCO | 918 Mbit/s | 864 Mbit/s | `openvpn` ~0%; ~42% total in upload, ~7% in download |

- Both ends changed: the baseline client ran OpenVPN Connect without DCO, so this is not a
  server-only comparison.
- With DCO the `openvpn` process no longer shows up in `top`: the work moves to kernel
  softirq (`si` ~37% during upload, ~6% during download), which also includes the iperf3
  traffic itself.
- The result is close to the ceiling of a 1 Gbit/s path: with a TCP MSS of 1400 each
  1492-byte outer packet carries 1400 bytes of payload, about 915 Mbit/s of TCP goodput.

## Rollback

```bash
sed -i 's#ghcr.io/open-riolabs/openvpn-server-dco:2.7.0#d3vilh/openvpn-server:latest#' docker-compose.yaml
docker compose up -d openvpn
```

## Clients

- OpenVPN 2.6+ clients are compatible.
- Windows: OpenVPN GUI 2.6+/2.7 and OpenVPN Connect use the `ovpn-dco-win` driver.
- The `.ovpn` profile must not contain `compress`, `comp-lzo` or `fragment`.
- A client without DCO encrypts in userspace and caps throughput long before the server
  does (see [Benchmark](#benchmark)).
- **OpenVPN Connect:** in *Settings* turn on *Data Channel Offload (DCO)* and set
  *Security Level* to *Preferred*. With *Legacy* the connection fails with
  `non-preferred data channel algorithms are not compatible with dco`.

### MTU

Linux DCO does not apply `mssfix`. In the benchmark the TCP sessions through the tunnel
negotiated an MSS of 1400 (`iperf3 -V` prints `TCP MSS`), so outer packets stayed under
1500 bytes. If your clients negotiate 1460, packets of 1552 bytes get fragmented: watch
the counter before and after a test and, if it grows a lot, lower `tun-mtu` (1448 is the
maximum on a 1500-byte IPv4 path with AES-GCM).
```bash
docker exec openvpn awk '/^Ip:/{if(!h){split($0,k);h=1}else{for(i=2;i<=NF;i++) if(k[i]~/FragCreates/) print k[i], $i}}' /proc/net/snmp
```

## CI

`.github/workflows/build.yml` builds `linux/amd64` and `linux/arm64` and publishes to
`ghcr.io/<owner>/openvpn-server-dco` on every push to `master`, on `v*` tags, manually
(with a selectable OpenVPN version) and every Monday to pick up base image updates.
The `latest` tag is only published from `master`.
