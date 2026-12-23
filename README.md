# Secure VPN Infrastructure

I built this VPN myself, from scratch: WireGuard running in Docker, on a Cloud VM that I configured and secured by hand. Prometheus and Grafana run on top so I can actually see what the server is doing.

[Watch the demo](PLACEHOLDER_LIEN_VIDEO): my IP changing live, the tunnel working, the dashboard updating in real time.

---

## What this project includes

- A working, encrypted VPN tunnel. I did not just assume it was encrypted, I checked it with Wireshark.
- A server that is actually hardened: SSH keys only, a firewall that only opens the ports it needs, fail2ban against brute-force attempts, and automatic security updates.
- Everything running through Docker Compose: WireGuard, Prometheus and Grafana, all managed together.
- Live monitoring dashboards in Grafana.
- A tested answer to "why not Kubernetes": I actually tried it, it crashed the server, and I explain why below instead of skipping the question.

## Architecture

```
┌─────────────┐      Encrypted tunnel (UDP 51820)        ┌──────────────────────────┐
│   Client    │ ◀─────────────────────────────────────▶ │   GCP server (e2-micro)  │
│   (Windows) │                                          │   Ubuntu 22.04 LTS       │
│   10.8.0.2  │                                          │   Docker Compose:        │
└─────────────┘                                          │   - WireGuard (10.8.0.1) │
                                                         │   - Node Exporter        │
                                                         │   - Prometheus           │
                                                         │   - Grafana              │
                                                         └──────────────────────────┘
```

## Tools used

| Category | Tools |
|---|---|
| VPN | WireGuard (Curve25519 encryption, UDP) |
| Infrastructure | Google Cloud Platform (Compute Engine, e2-micro) |
| Containers | Docker, Docker Compose |
| Monitoring | Prometheus, Grafana, Node Exporter |
| Security | SSH key-only auth, restricted firewall, fail2ban, IAM |
| Validation | Wireshark, to confirm the encryption actually works |

## Security

I wanted a VPN that is genuinely difficult to break into, not just one that works. So:

- Password login over SSH is disabled. Keys only.
- The firewall only allows the traffic the project actually needs.
- fail2ban bans anyone trying to brute-force the SSH port.
- Security updates apply automatically.
- No secrets are stored in this repository. See `.gitignore` and `wg0.conf.example` for how that is handled.

## Monitoring

I imported the "Node Exporter Full" dashboard into Grafana to track CPU, RAM, disk usage and network traffic, including the `wg0` tunnel interface itself.

![Grafana dashboard](PLACEHOLDER_SCREENSHOT_GRAFANA)

## Kubernetes: tested, and not used here

Rather than assume Kubernetes was not needed, I tested it directly. I installed k3s on the same VM, and it crashed: 1GB of RAM was not enough once WireGuard and the monitoring stack were already running. I diagnosed the crash, cleaned everything up properly, and confirmed that the Docker Compose stack recovered on its own afterward, thanks to `restart: unless-stopped`. The full explanation is in [documentation-technique.md](documentation-technique.md#bloc-8).

## Repository structure

```
.
├── README.md
├── Dockerfile
├── docker-compose.yml
├── prometheus.yml
├── wg0.conf.example
├── .gitignore
├── documentation-technique.md
└── docs/
    └── screenshots/
```

## Reproducing this project

```bash
git clone git@github.com:houssam-ben-othman/secure-vpn-infrastructure.git
cd secure-vpn-infrastructure
sudo install -D -m 600 wg0.conf.example /etc/wireguard/wg0.conf
# edit /etc/wireguard/wg0.conf with your own keys (wg genkey)
sudo docker compose up -d
```

## Full documentation

The detailed write-up, including the reasoning behind each choice and every issue I ran into along the way, is available in [documentation-technique.md](documentation-technique.md).

## How this project was built

I am a first-year engineering student, and I built this project through self-directed learning, using Claude (Anthropic) as a tutor rather than a shortcut. Every step started with theory, followed by questions to check that I actually understood it, and I validated each action manually before applying it to the live infrastructure. The incidents documented in this repository (the Kubernetes crash, a Docker networking conflict, an SSH configuration mistake) were diagnosed and fixed by me.

One rule was respected throughout the project: no private key, password, or secret was ever shared with the assistant, only public keys, file permissions, or masked output when needed. This reflects the same security discipline applied to the server itself.
