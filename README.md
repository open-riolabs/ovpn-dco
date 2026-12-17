# openvpn-server-dco

Immagine Docker di **OpenVPN 2.7 con DCO (Data Channel Offload)**, basata su
[`d3vilh/openvpn-server`](https://github.com/d3vilh/openvpn-server) e compatibile con
[`d3vilh/openvpn-ui`](https://github.com/d3vilh/openvpn-ui).

Con DCO la cifratura del traffico avviene nel kernel (modulo `ovpn`), non nel processo
`openvpn` single-thread: throughput molto più alto e CPU molto più bassa.

## Requisiti host

| Requisito | Verifica |
|---|---|
| Linux >= 6.16 (modulo `ovpn` incluso) | `uname -r` · `modinfo ovpn` |
| CPU con AES-NI | `grep -c aes /proc/cpuinfo` (> 0) |
| Docker + compose plugin | `docker compose version` |

Kernel più vecchi: usare il modulo da
[ovpn-backports](https://github.com/OpenVPN/ovpn-backports).

## 1. Caricare il modulo all'avvio

```bash
echo ovpn | sudo tee /etc/modules-load.d/ovpn.conf
sudo modprobe ovpn
lsmod | grep ovpn
```

## 2. Immagine

**Da GHCR:**
```bash
docker pull ghcr.io/OWNER/openvpn-server-dco:2.7.0
```

**Build locale:**
```bash
docker build -t openvpn-server-dco:2.7.0 .
docker build --build-arg OVPN_VERSION=2.7.1 -t openvpn-server-dco:2.7.1 .
```
La build fallisce apposta se il binario non riporta `[DCO]` in `openvpn --version`.

## 3. Compose

Vedi [`docker-compose.example.yaml`](docker-compose.example.yaml). Rispetto all'originale
cambia solo l'immagine del servizio `openvpn`. Serve `cap_add: NET_ADMIN`.

## 4. server.conf compatibile con DCO

```
topology subnet
data-ciphers AES-256-GCM:AES-128-GCM:CHACHA20-POLY1305
# NON usare: comp-lzo, compress, fragment, cipher non-AEAD (es. AES-256-CBC)
```
Controllo rapido:
```bash
grep -nE '^(cipher|data-ciphers|comp|compress|fragment|topology)' /path/server.conf
```

## 5. Verifica

```bash
docker compose up -d openvpn
docker logs openvpn 2>&1 | grep -iE 'dco|OpenVPN 2\.'
docker exec openvpn ip -d link show tun0 | grep -i ovpn
```
- DCO attivo → log con `DCO version: ...`, `ip -d link` mostra tipo `ovpn`
- DCO non attivo → log `DCO disabled because ...` indica l'opzione da rimuovere

Test di throughput:
```bash
# server
docker run -d --rm --name iperf -p 5201:5201 -p 5201:5201/udp networkstatic/iperf3 -s
# client (tramite VPN)
iperf3 -c <IP_LAN_SERVER> -t 20 -P 4
iperf3 -c <IP_LAN_SERVER> -t 20 -P 4 -R
docker stop iperf
```

## Rollback

```bash
sed -i 's#ghcr.io/OWNER/openvpn-server-dco:2.7.0#d3vilh/openvpn-server:latest#' docker-compose.yaml
docker compose up -d openvpn
```

## Client

- Client 2.6+ compatibili.
- Windows: OpenVPN GUI 2.6+/2.7 e OpenVPN Connect usano il driver `ovpn-dco-win`.
- Il `.ovpn` non deve contenere `compress`, `comp-lzo` o `fragment`.

## CI

`.github/workflows/build.yml` costruisce `linux/amd64` e `linux/arm64` e pubblica su
`ghcr.io/<owner>/openvpn-server-dco` a ogni push su `main`, tag `v*`, manualmente
(con versione OpenVPN a scelta) e ogni lunedì per includere gli aggiornamenti della base.
