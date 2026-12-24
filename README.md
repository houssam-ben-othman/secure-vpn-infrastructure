# Secure VPN Infrastructure

![CI](https://github.com/houssam-ben-othman/secure-vpn-infrastructure/actions/workflows/ci.yml/badge.svg)

I built this VPN from scratch to learn how networks, Linux, Docker and security work together. WireGuard runs in Docker on a small cloud server, and Prometheus and Grafana show me what the server is doing.

**Start here:** [Security review](docs/SECURITY-REVIEW.md), the security problems I found in my own project and how I fixed them.

## What it includes

- An encrypted VPN tunnel, checked with Wireshark.
- A hardened server: SSH keys only, a restricted firewall, fail2ban and automatic security updates.
- Everything running through Docker Compose: WireGuard, Prometheus and Grafana, all managed together.
- Monitoring reachable only through the VPN.
- A CI that looks for secrets and mistakes before each merge.
- A tested answer to "why not Kubernetes": I tried it, it crashed the server, and I explain why below.

## Architecture

```
┌─────────────┐    Encrypted tunnel       ┌───────────────────────────────────────┐
│   Client    │      (UDP 51820)          │  GCP server (e2-micro)                │
│  (Windows)  │ ◀─────────────────────▶  │  Ubuntu 22.04 LTS                     │
│  10.8.0.2   │                           │                                       │
└─────────────┘                           │  Docker Compose:                      │
                                          │  - WireGuard      10.8.0.1            │
                                          │  - Grafana        VPN clients only    │
                                          │  - Prometheus     server only         │
                                          │  - node-exporter  server only         │
                                          └───────────────────────────────────────┘
```

## Demo

Without the VPN:

![IP without the VPN](docs/screenshots/ip-off.png)

With the VPN:

![IP with the VPN](docs/screenshots/ip-on.png)

## Tools used

| Category | Tools |
|---|---|
| VPN | WireGuard (Curve25519 key exchange, UDP) |
| Cloud | Google Cloud (Compute Engine) |
| Containers | Docker, Docker Compose |
| Monitoring | Prometheus, Grafana, node-exporter |
| Security | SSH through Google IAP, restricted firewall, fail2ban, gitleaks, hadolint |
| Validation | Wireshark, to confirm the encryption actually works |
| CI | GitHub Actions |

## Security choices

I wanted a VPN that is genuinely difficult to break into, not just one that works. So:

- Only the VPN port is open to the Internet. SSH goes through Google IAP, with keys only.
- fail2ban bans anyone trying to brute-force SSH.
- Security updates apply automatically.
- The private key stays on the server. It is not in Git or in the Docker image.
- Monitoring is not exposed to the Internet.
- Image versions are pinned, so updates are my decision.
- `main` is protected: every change needs a pull request and a passing CI.

## Monitoring

I imported the "Node Exporter Full" dashboard into Grafana to track CPU, RAM, disk usage and network traffic, including the `wg0` tunnel interface itself.

![Grafana dashboard](docs/screenshots/grafana.png)

## Kubernetes: tested, and not used here

Rather than assume Kubernetes was not needed, I tested it directly. I installed k3s on the same VM, and it crashed: 1 GB of RAM was not enough once WireGuard and the monitoring stack were already running. I removed it, and the Docker Compose stack recovered on its own afterward, thanks to `restart: unless-stopped`. The full explanation is in the [technical documentation](docs/technical-documentation.md).

## Repository structure

```
.
├── .github/workflows/ci.yml    Automatic checks on each pull request
├── docs/
│   ├── SECURITY-REVIEW.md      Problems found and how they were fixed
│   ├── technical-documentation.md  Detailed notes on each step
│   └── screenshots/            Images used in the documentation
├── Dockerfile                  Builds the WireGuard image
├── entrypoint.sh               Starts the VPN and closes it properly
├── docker-compose.yml          Runs the four services together
├── prometheus.yml              Tells Prometheus what to measure
├── wg0.conf.example            VPN config example, without real keys
├── .gitignore                  Files that must never be published
├── LICENSE                     MIT license
└── README.md                   This page
```

## Run it yourself

You need an Ubuntu server with Docker, and UDP port 51820 open in its firewall.

```bash
git clone https://github.com/houssam-ben-othman/secure-vpn-infrastructure.git
cd secure-vpn-infrastructure
```

**1. Let the server forward the VPN traffic.** Add this line to `/etc/sysctl.conf`:

```
net.ipv4.ip_forward=1
```

Then apply it, and hide the VPN clients behind the server's address (replace `ens4` with your network interface):

```bash
sudo sysctl -p
sudo iptables -t nat -A POSTROUTING -o ens4 -j MASQUERADE
sudo apt install iptables-persistent   # keeps the rule after a reboot
```

**2. Create the VPN config**, then add your own keys (`wg genkey`):

```bash
sudo mkdir -p /etc/wireguard
sudo cp wg0.conf.example /etc/wireguard/wg0.conf
sudo chmod 600 /etc/wireguard/wg0.conf
sudo nano /etc/wireguard/wg0.conf
```

**3. Start everything:**

```bash
sudo docker compose up -d
```

Once connected to the VPN, open `http://10.8.0.1:3000` and change the default Grafana password.

## Full documentation

The detailed write-up, including the reasoning behind each choice and the issues I ran into along the way, is available in the [technical documentation](docs/technical-documentation.md).

## How I built it

I am a first-year engineering student, and I built this project through self-directed learning, using Claude (Anthropic) as a tutor rather than a shortcut. It explained the theory, asked me questions to check that I actually understood, and reviewed my work. I ran and tested every step myself on the live server, and we worked through the incidents together.

## Status

v1 is almost finished. Next idea: rebuild the server automatically with Terraform.
