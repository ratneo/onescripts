# onescripts

![OS](https://img.shields.io/badge/OS-Debian%2012%20(Bookworm)-A81D33?logo=debian&logoColor=white)
![Shell](https://img.shields.io/badge/Shell-Bash-4EAA25?logo=gnu-bash&logoColor=white)

A personal collection of one-click Bash scripts and operational notes for provisioning, hardening, tuning, and benchmarking Debian-based Linux servers.

## Table of Contents

- [Prerequisites & Warnings](#prerequisites--warnings)
- [Repository Structure](#repository-structure)
- [Modules & Quick Start](#modules--quick-start)
  - [1. Cloud-Init & System Tuning (`cloud-init/`)](#1-cloud-init--system-tuning-cloud-init)
  - [2. Proxy & Traffic Forwarding (`gfw/`)](#2-proxy--traffic-forwarding-gfw)
  - [3. Network Testing & Benchmarks (`test/`)](#3-network-testing--benchmarks-test)
  - [4. Utilities (`utils/`)](#4-utilities-utils)
- [Configuration & Service Reference](#configuration--service-reference)
- [Quick Snippets](#quick-snippets)
- [Disclaimer](#disclaimer)

## Prerequisites & Warnings

- **Supported OS**: Designed and tested for **Debian Stable (Debian 12 Bookworm)**.
- **Privileges**: All scripts require `root` privileges.
- **Dependencies**: Ensure `curl` is installed before running remote one-liners:
  ```bash
  apt update && apt install -y curl
  ```

> [!WARNING]
> **Review scripts before running in production.** Several scripts contain opinionated or personal defaults:
> - `cloud-init/init.sh` configures Debian 12 (Bookworm) DEB822 HTTPS APT sources (`/etc/apt/sources.list.d/debian.sources`), installs SSH public keys from GitHub user `wesleywxie`, changes the SSH port to **`30022`**, configures Fail2Ban with `nftables` for port `30022`, and configures `systemd-resolved` with DNS over TLS (Cloudflare + Google).
> - `cloud-init/network.sh` clears existing `/etc/sysctl.d/*.conf` and `/etc/sysctl.conf` files before applying BBR + FQ and kernel tuning parameters.
> - Fork the repository or download and inspect scripts locally before execution if you need different SSH keys, ports, or package versions.

## Repository Structure

```text
onescripts/
├── cloud-init/              # Server initialization, Fail2Ban, and BBR/sysctl tuning
│   ├── README.md            # Locale, timezone, cloud kernel, and swap notes
│   ├── init.sh              # Base packages, APT sources, SSH hardening, Fail2Ban, systemd-resolved (DoT)
│   ├── network.sh           # BBR + FQ, sysctl/ulimit optimization, rc.local persistence
│   └── fail2ban.sh          # Standalone Fail2Ban + nftables setup
├── gfw/                     # Proxy servers and traffic relay installers
│   ├── README.md            # One-liners and WGCF reference
│   ├── xray.sh              # Xray-core + Nginx + Certbot (Trojan/VMess/SS)
│   ├── xray-mini.sh         # Lightweight Xray-core (Shadowsocks + local SOCKS5)
│   ├── singbox.sh           # sing-box (Shadowsocks)
│   ├── hysteria.sh          # Hysteria v2 (requires pre-issued TLS certs)
│   ├── realm.sh             # Realm TCP/UDP port relay
│   └── gost.sh              # GOST v2 tunnel and forwarding service
├── test/                    # Route tracing and server benchmarks
│   ├── README.md            # Media unlock, traceroute, and benchmark one-liners
│   └── check_network.sh     # Interactive China mainland return-route & IP quality test
└── utils/                   # Operational utility guides
    ├── restic/README.md     # Restic + Rclone backup setup notes
    └── aria2/README.md      # Reserved for aria2 notes
```

## Modules & Quick Start

### 1. Cloud-Init & System Tuning (`cloud-init/`)

Automates initial VM setup, SSH/Fail2Ban hardening, DNS over TLS (`systemd-resolved`), and TCP congestion control (`bbr` + `fq`). See [cloud-init/README.md](cloud-init/README.md) for locale, timezone, cloud kernel, and swap snippets.

| Script | Description |
| --- | --- |
| [`init.sh`](cloud-init/init.sh) | Configures Debian Bookworm DEB822 APT sources, installs common admin/network tools, sets up Fail2Ban (`nftables`), installs SSH keys & moves SSH to port `30022`, and configures `systemd-resolved` (Cloudflare + Google DoT). |
| [`network.sh`](cloud-init/network.sh) | Enables BBR + FQ, tunes TCP/UDP buffers & MPTCP in `sysctl`, raises `nofile`/`nproc` limits, and persists settings via `rc-local.service`. |
| [`fail2ban.sh`](cloud-init/fail2ban.sh) | Standalone Fail2Ban + `nftables` setup protecting `sshd` on port `30022` (`maxretry=3`, `bantime=48h`). |

```bash
# Base server initialization
bash <(curl -Ls https://raw.githubusercontent.com/ratneo/onescripts/main/cloud-init/init.sh)

# BBR + FQ and kernel network tuning
bash <(curl -Ls https://raw.githubusercontent.com/ratneo/onescripts/main/cloud-init/network.sh)

# Standalone Fail2Ban (nftables)
bash <(curl -Ls https://raw.githubusercontent.com/ratneo/onescripts/main/cloud-init/fail2ban.sh)
```

### 2. Proxy & Traffic Forwarding (`gfw/`)

Deploys proxy and relay services managed by `systemd`. See [gfw/README.md](gfw/README.md) for full details and WGCF usage.

| Script | Component (Pinned Version) | Default Ports / Protocols | Notes |
| --- | --- | --- | --- |
| [`xray.sh`](gfw/xray.sh) | Xray-core (`v1.8.24`) + Nginx + Certbot | `2053` (Trojan TLS), `2096` (Trojan gRPC / VMess WS TLS), `2095` (VMess WS), `61481` (SS), `127.0.0.1:7890` (SOCKS5) | Interactive prompt for domain, passwords, and WS path; requests Let's Encrypt cert automatically. |
| [`xray-mini.sh`](gfw/xray-mini.sh) | Xray-core (`v1.8.24`) | `61481` (Shadowsocks `chacha20-poly1305`), `127.0.0.1:7890` (SOCKS5) | Minimal setup without Nginx or TLS certificates. |
| [`singbox.sh`](gfw/singbox.sh) | sing-box (`v1.4.0`) | `61481` (Shadowsocks `chacha20-ietf-poly1305`) | Supports `amd64`, `arm64`, `armv7`. |
| [`hysteria.sh`](gfw/hysteria.sh) | Hysteria (`v2.0.0`) | `2083` (Hysteria v2), outbound via `127.0.0.1:7890` | Requires existing Let's Encrypt certs at `/etc/letsencrypt/live/<domain>/`. |
| [`realm.sh`](gfw/realm.sh) | Realm (`v2.4.6`) | Configurable in `/opt/realm/config.toml` | Lightweight Rust TCP/UDP relay (`x86_64`, `aarch64`). |
| [`gost.sh`](gfw/gost.sh) | GOST (`v2.11.5`) | Configurable in `/opt/gost/config.toml` | Includes `/opt/gost/config.toml.example` with port/CDN/WS relay examples. |

```bash
# Xray (Full: Nginx + Certbot + Trojan/VMess/SS)
bash <(curl -Ls https://raw.githubusercontent.com/ratneo/onescripts/main/gfw/xray.sh)

# Xray Mini (Shadowsocks only)
bash <(curl -Ls https://raw.githubusercontent.com/ratneo/onescripts/main/gfw/xray-mini.sh)

# sing-box
bash <(curl -Ls https://raw.githubusercontent.com/ratneo/onescripts/main/gfw/singbox.sh)

# Hysteria v2 (install TLS certificates first)
bash <(curl -Ls https://raw.githubusercontent.com/ratneo/onescripts/main/gfw/hysteria.sh)

# Realm relay
bash <(curl -Ls https://raw.githubusercontent.com/ratneo/onescripts/main/gfw/realm.sh)

# GOST v2 relay
bash <(curl -Ls https://raw.githubusercontent.com/ratneo/onescripts/main/gfw/gost.sh)
```

### 3. Network Testing & Benchmarks (`test/`)

Provides an interactive return-route tracer (using `besttrace` across Wuhan, Guangzhou, Shanghai, Beijing, and Chengdu for Telecom/Unicom/Mobile) plus IP quality checking. See [test/README.md](test/README.md) for additional media unlock, traceroute (`NextTrace`/`BestTrace`), and benchmark (`iperf3`, `yabs`, `ecs`, `Speedtest`) commands.

```bash
bash <(curl -Ls https://raw.githubusercontent.com/ratneo/onescripts/main/test/check_network.sh)
```

### 4. Utilities (`utils/`)

- **Backup (`restic` + `rclone`)**: Installation and initial setup commands in [utils/restic/README.md](utils/restic/README.md).
- **Download (`aria2`)**: Placeholder directory at [utils/aria2/README.md](utils/aria2/README.md).

## Configuration & Service Reference

| Service | Systemd Unit | Configuration File |
| --- | --- | --- |
| Fail2Ban | `fail2ban.service` | `/etc/fail2ban/jail.local`, `/etc/nftables/fail2ban.conf` |
| systemd-resolved | `systemd-resolved.service` | `/etc/systemd/resolved.conf.d/99-dot.conf` |
| Xray | `xray.service` | `/usr/local/etc/xray/config.json` |
| sing-box | `sbox.service` | `/opt/singbox/config.json` |
| Hysteria v2 | `hysteria.service` | `/opt/hysteria/config.yaml` |
| Realm | `realm.service` | `/opt/realm/config.toml` |
| GOST v2 | `gost.service` | `/opt/gost/config.toml` |

Common management commands:

```bash
systemctl status <service>
systemctl restart <service>
journalctl -u <service> -f
```

## Quick Snippets

### Fping

Scan a CIDR subnet or a list of targets from a file and display reachable hosts with latency stats:

```bash
fping -c 2 -a -g 23.106.143.0/24 2>&1 | grep min
fping -c 2 -a < 45102-0-2095.txt 2>&1 | grep min
```

## Disclaimer

These scripts are maintained primarily for personal infrastructure automation and pin specific upstream release versions. Always audit scripts before executing them on production hosts, and ensure compliance with your local laws and hosting provider terms of service.
