# Technical documentation: Secure VPN Infrastructure

This document explains how this project was built, block by block. It covers the reasoning behind each decision, not just the commands that were run.

Some choices were changed later, after I reviewed my own project. The problems and their fixes are listed in the [security review](SECURITY-REVIEW.md).

---

## Architecture overview

```
+---------------------+         Internet             +-----------------------------------+
|   Client PC         | <----(encrypted tunnel)----> |   GCP server (cloud)              |
|   (Windows)         |      UDP port 51820          |   vpn-server                      |
|                     |                              |   Ubuntu 22.04 LTS                |
|   VPN IP: 10.8.0.2  |                              |   e2-micro, us-central1           |
+---------------------+                              |   VPN IP: 10.8.0.1                |
                                                     |   Public IP: <SERVER_PUBLIC_IP>   |
                                                     |   Internal GCP IP: 10.128.0.2     |
                                                     +-----------------------------------+
                                                                        |
                                                                        | NAT + IP forwarding
                                                                        v
                                                                     Internet
                                                               (normal outgoing traffic)
```

Summary: a WireGuard VPN built from scratch, hosted on a Google Cloud VM, using Curve25519 encryption, full traffic routing, and a complete security setup (key-only SSH, restricted firewall, fail2ban).

---

## Block 1: Network fundamentals

- The internet is a network of networks: thousands of independent networks (ISPs, companies, cloud providers) connected through shared protocols such as IP, TCP and UDP.
- Private vs public IP: a private IP is only unique inside a local network and can repeat elsewhere. A public IP is unique across the entire internet.
- TCP vs UDP: TCP is reliable and ordered, with delivery confirmation, used for web browsing, email, and file transfers. UDP is fast with no delivery guarantee, used for streaming, gaming, and VPNs.
- Why WireGuard uses UDP instead of TCP: to avoid a TCP-over-TCP meltdown. Traffic inside the tunnel is often already TCP, for example a normal web page. If that TCP traffic were wrapped inside another TCP connection for the tunnel itself, the two reliability systems would interfere with each other and cause slowdowns or stalls. UDP lets the inner protocol handle its own reliability.
- NAT translates a private IP into a public IP and back, using a table that maps private IP plus port to public IP plus port. It blocks unsolicited incoming connections by default, which makes it harder to host a server from a home network.
- CIDR notation, written as IP/n, where n is the number of fixed bits. /32 means one exact address, which is restrictive. /24 means 256 addresses. The smaller the number, the wider the range.

### Why host in the cloud instead of at home
A home router's NAT blocks unsolicited incoming connections by default. A cloud server has a public IP that can be reached directly, with no need to work around NAT.

---

## Block 2: Cloud infrastructure

### Choosing a provider
Oracle Cloud was considered first, since its Always Free tier is generous (4 OCPU, 24GB RAM). Account creation failed repeatedly, most likely due to an overly strict anti-fraud check. AWS was considered next, but its permanent free EC2 tier was removed in July 2025 and replaced with only 6 months of credit. GCP was selected in the end: the e2-micro instance is permanently free, but limited to three US regions (us-west1, us-central1, us-east1) and 1GB of RAM.

### Configuration and reasoning
| Setting | Value | Reason |
|---|---|---|
| Machine type | e2-micro | The only type covered by Always Free |
| Region | us-central1 (Iowa) | One of the three regions eligible for Always Free |
| Disk | Standard, 30GB | The "balanced" disk type is not free, only "standard" is |
| OS | Ubuntu 22.04 LTS | Widely documented, long-term support |

### Note on cost estimation
The GCP cost calculator always shows the raw list price, never the Always Free discount, which only applies on the actual bill. The estimate shown during setup should not be confused with the real cost.

The account started with a 90-day free trial and 260 euros of credit. The billing account needs to be manually upgraded to a full account before the trial ends, so that Always Free takes over. Otherwise the resources stop.



## Block 3: Linux administration

- File system layout: a single root (/), unlike Windows drive letters. ~ is a shortcut to the home directory.
- Permissions (rwx): owner, group, others, and the numeric notation (600 means read and write for the owner only).
- sudo: temporary privilege escalation, a security principle that avoids staying logged in as root at all times.
- systemd and systemctl: managing background services (daemons) that keep running independently of a user session, which applies directly to WireGuard and Docker later on.



## Block 4: Cryptography and a working VPN

### Cryptography basics
- Symmetric encryption uses one key to encrypt and decrypt. It is fast, but requires a safe way to share that key first.
- Asymmetric encryption uses a public key (safe to share) and a private key (never shared), which solves the key exchange problem.
- WireGuard, like HTTPS, uses a hybrid system: asymmetric encryption is used once, to agree on a shared secret through Diffie-Hellman, and symmetric encryption handles the actual traffic afterward, since it is much faster.
- WireGuard uses Curve25519, an elliptic curve algorithm with short keys (32 bytes) and strong security.
- WireGuard supports only one set of algorithms, with no configuration options. This is often described as "security through simplicity": it removes the risk of an administrator picking a weak algorithm by mistake, unlike OpenVPN or IPsec, which leave that choice open.

### Key structure
Each peer, server or client, generates its own key pair. The server holds its own private key and the client's public key. The client holds its own private key and the server's public key. Neither side ever needs, or transmits, the other side's private key.

### Server configuration (/etc/wireguard/wg0.conf)
```ini
[Interface]
PrivateKey = <server private key>
Address = 10.8.0.1/24
ListenPort = 51820

[Peer]
PublicKey = <client public key>
AllowedIPs = 10.8.0.2/32
```

### Client configuration
```ini
[Interface]
PrivateKey = <client private key>
Address = 10.8.0.2/24
DNS = 1.1.1.1

[Peer]
PublicKey = <server public key>
AllowedIPs = 0.0.0.0/0
Endpoint = <server public IP>:51820
```


### Enabling internet access through the tunnel
Without this step, the VPN works in the sense that pinging 10.8.0.1 succeeds, but the client loses internet access once connected, because the server does not know how to forward the packets onward.

1. IP forwarding, set in /etc/sysctl.conf: `net.ipv4.ip_forward=1`. This lets the kernel forward packets that are not addressed to it.
2. NAT masquerade: `sudo iptables -t nat -A POSTROUTING -o ens4 -j MASQUERADE`. This rewrites the source IP of outgoing packets so they appear to come from the server's public IP, the same principle as a home router's NAT, described in block 1.
3. Persistence: `iptables-persistent`, so the rule survives a reboot.

### Cloud firewall
A GCP rule allows inbound UDP on port 51820, currently open to 0.0.0.0/0 since the client's IP is not fixed.

### Verifying the encryption
Traffic before and after enabling the VPN was compared using a Wireshark capture. Without the VPN, Wireshark decodes the packet all the way down to the application content, including readable HTTP text. With the VPN enabled, Wireshark recognizes the outer envelope as "WireGuard Protocol" but cannot decode anything past that: only raw, unreadable data. The proof is not the protocol label itself, but the fact that analysis stops there.

Without the VPN:

![Wireshark without the VPN](screenshots/wireshark-off.png)

With the VPN:

![Wireshark with the VPN](screenshots/wireshark-on.png)

### Test results
- ping 10.8.0.1 (server VPN IP): 0% loss, about 109ms
- ping 8.8.8.8 through the tunnel: 0% loss, about 108ms
- ping google.com through the tunnel (DNS resolution plus connectivity): 0% loss, about 118ms
- Latency is slightly higher than a direct ping, since the path is longer: client, tunnel, server, internet, destination.

---

## Block 5: Hardening the server

### Guiding principle: defense in depth
No single layer of protection is relied upon. Several independent layers are stacked instead.

### Restricted SSH firewall
The default rule, default-allow-ssh, allowed 0.0.0.0/0, which is too open and a target for constant automated scans. It was first restricted to a personal IP (/32) plus Google's IAP range (35.235.240.0/20). The personal IP was later removed, since it changes regularly, so only the IAP range remains.

The IAP range is needed because the "Connect" button in the GCP console goes through Identity-Aware Proxy, not directly through a personal IP. Without that range, browser-based SSH access breaks.

This remains secure because there are two independent layers: the firewall controls the source IP, and IAP additionally requires authentication through a Google account with IAM permission on this specific project. An attacker cannot simply spoof that IP range to get through, since IAM authentication would still be required.

### SSH key-only login
```
# /etc/ssh/sshd_config
PasswordAuthentication no
```
This was followed by `sudo systemctl restart ssh`.

A safety rule that was followed throughout: always test a new SSH connection in a new tab before closing the current session, to avoid ever being locked out.

### fail2ban
fail2ban watches /var/log/auth.log and automatically bans an IP after too many failed login attempts.

```ini
# /etc/fail2ban/jail.local
[sshd]
enabled = true
port = 22
filter = sshd
logpath = /var/log/auth.log
maxretry = 3
bantime = 3600
findtime = 600
```

fail2ban was added even though SSH is already locked down with IP restriction and keys, following the defense-in-depth principle: an extra layer in case another protection is ever weakened or misconfigured, for example if IP access needs to be temporarily widened.

### Automatic security updates
unattended-upgrades is already active by default on GCP's Ubuntu image, confirmed by checking /etc/apt/apt.conf.d/20auto-upgrades.

---

## Block 6: Dockerizing the server

- A VM carries its own full kernel, with strong isolation and a heavier footprint. A container shares the host machine's kernel, is lighter, and starts in seconds.
- An image is a fixed, read-only template. A container is a running instance of that image.
- A Dockerfile lists the instructions used to build an image. FROM sets the base image, RUN executes during the build, COPY brings files into the image, and CMD is the command that runs when the container starts.

### Dockerfile
```dockerfile
# Start from Ubuntu
FROM ubuntu:22.04

# Install the VPN tools
RUN apt-get update && apt-get install -y --no-install-recommends wireguard-tools iproute2 iptables

# Add our script
COPY entrypoint.sh /entrypoint.sh

# Run our script
CMD ["bash", "/entrypoint.sh"]
```

In the first version, wg0.conf was copied into the image, which meant the private key was stored in one of its layers. The file now stays on the server and is mounted in read-only mode when the container starts. The image was also reduced from 1.08GB to 269MB by installing only the required packages.

### Issue 1: the container stopped right after starting
Symptom: `docker ps` showed nothing, and `docker ps -a` showed `Exited (0)`.

Cause: a Docker container stops as soon as its main command (CMD) finishes. `wg-quick up wg0` configures the interface and then exits immediately. On a native install this is not a problem, since the interface stays up independently of the command. Inside a container, this becomes an issue.

Fix: `&& sleep infinity` was added at the end of CMD to keep the container alive after configuration. This logic was later moved to entrypoint.sh, which also closes the tunnel when the container stops.

### Issue 2: the tunnel worked (ping 10.8.0.1 succeeded) but there was no internet access (ping 8.8.8.8 failed)
Cause: Docker's default network mode (bridge) gives each container its own isolated network namespace, with a virtual bridge (docker0) that adds an extra layer of NAT. WireGuard already handles its own routing and NAT, so stacking Docker's NAT on top created a conflict that broke internet routing. The IP forwarding enabled on the host in block 4 did not apply inside this isolated namespace.

An initial attempt, `--sysctl net.ipv4.ip_forward=1` at launch, enabled forwarding inside the container but did not resolve the double NAT issue.

The fix that worked was `--network host`: the container shares the host VM's network stack directly, with no isolation and no virtual bridge. This is a documented tradeoff for cases like WireGuard that require low-level network access.

### Run command (before Docker Compose)
```bash
sudo docker run -d --name wireguard-container \
  --cap-add=NET_ADMIN \
  --device=/dev/net/tun \
  --network host \
  wireguard-custom
```
- `--cap-add=NET_ADMIN`: the Linux capability needed to create a network interface
- `--device=/dev/net/tun`: access to the kernel device WireGuard needs
- `--network host`: shares the host's network stack, with no isolation

### Results
- ping 10.8.0.1 (tunnel): 0% loss, about 129ms
- ping 8.8.8.8 (internet routing through the container): 0% loss, about 167ms
- Slightly higher latency than the native version, since resources are now shared with Docker on a limited e2-micro VM

---

## Block 7: Docker Compose and monitoring (Prometheus and Grafana)

### Docker Compose
Compose is a declarative tool: the final desired state is described in a YAML file, and Compose translates it into the corresponding Docker actions. This replaces the manual management of several long, interdependent `docker run` commands. `restart: unless-stopped` is the Docker equivalent of `systemctl enable`, restarting the container automatically after a crash or a VM reboot.

### Monitoring stack architecture
```
Node Exporter (exposes VM metrics) --pulled every 15s--> Prometheus (stores) --> Grafana (visualizes)
```
Node Exporter exposes system metrics (CPU, RAM, disk, network) on port 9100. Prometheus uses a pull model, querying targets on its own schedule rather than waiting for them to push data. Grafana does not collect anything itself; it connects to Prometheus as a data source and renders the data as dashboards.

### Final docker-compose.yml (4 services)
```yaml
name: wireguard-docker
services:
  wireguard:
    build: .
    container_name: wireguard-container
    cap_add:
      - NET_ADMIN
    devices:
      - /dev/net/tun
    network_mode: host
    restart: unless-stopped
    volumes:
      - /etc/wireguard/wg0.conf:/etc/wireguard/wg0.conf:ro
  node-exporter:
    image: prom/node-exporter:v1.12.1
    container_name: node-exporter
    restart: unless-stopped
    network_mode: host
    pid: host
    volumes:
      - /proc:/host/proc:ro
      - /sys:/host/sys:ro
      - /:/rootfs:ro
    command:
      - '--path.procfs=/host/proc'
      - '--path.sysfs=/host/sys'
      - '--collector.filesystem.mount-points-exclude=^/(sys|proc|dev|host|etc)($$|/)'
      - '--web.listen-address=127.0.0.1:9100'
  prometheus:
    image: prom/prometheus:v3.14.0
    container_name: prometheus
    restart: unless-stopped
    network_mode: host
    volumes:
      - ./prometheus.yml:/etc/prometheus/prometheus.yml
    command:
      - '--config.file=/etc/prometheus/prometheus.yml'
      - '--storage.tsdb.path=/prometheus'
      - '--web.listen-address=127.0.0.1:9090'
  grafana:
    image: grafana/grafana:13.2.9
    container_name: grafana
    restart: unless-stopped
    network_mode: host
    volumes:
      - grafana-data:/var/lib/grafana
    environment:
      - GF_SERVER_HTTP_ADDR=10.8.0.1

volumes:
  grafana-data:
```

prometheus.yml:
```yaml
global:
  scrape_interval: 15s

scrape_configs:
  - job_name: 'node-exporter'
    static_configs:
      - targets: ['localhost:9100']
```

### Result
The "Node Exporter Full" community dashboard (ID 1860) was imported and is functional, showing in real time: 2 CPU cores, 958 MiB total RAM, uptime, and system load, along with the network interfaces ens4 (physical), wg0 (VPN), docker0 (Docker's default bridge, present but unused since `--network host` is used), and lo (loopback).

![Services running](screenshots/services.png)

![Grafana dashboard](screenshots/grafana.png)

At the start of the graph, there is a peak, and then everything is stable. The server was very slow because its 1GB of RAM was almost full. A Google program installed on the VM, the Ops Agent, was already doing the same job as Prometheus. It was disabled to free some RAM, and 1GB of swap was added as a backup. After that, the server ran correctly.

---

## Block 8: Kubernetes, a feasibility test and a reasoned conclusion

### Approach
Rather than migrating to Kubernetes because it was on the roadmap, a feasibility test was run first on the existing infrastructure, to check whether it was realistic before committing to a full migration.

### Kubernetes concepts covered
A Pod is the smallest deployable unit, usually a single container. A Deployment describes how many replicas of a Pod to keep running and handles updates. A Service provides a stable address to reach a group of Pods that can change or restart. A cluster is a set of machines (nodes) coordinated by a control plane.

The core difference with Docker Compose is scope: Compose manages several containers on one machine, while Kubernetes orchestrates containers across several machines, constantly maintaining a desired state through self-healing, load balancing, and tolerance for the failure of an entire node.

k3s was chosen for this test: a lightweight Kubernetes distribution built for edge and IoT use cases, using the same API as standard Kubernetes but with a much smaller memory footprint. It was the only realistic option for a 1GB RAM VM.

### Feasibility test

Baseline measurement before installation:
```bash
free -h
# 958Mi total | 581Mi used | 231Mi available
```
This was already a warning sign: only 231Mi available before installing k3s, which usually needs at least 512Mi to run properly, with 0B of swap configured, meaning there was no cushion if memory ran out and Linux would kill processes directly through the OOM killer.

Installation:
```bash
curl -sfL https://get.k3s.io | sh -
```

Result: the VM crashed. The terminal froze, and a second SSH session could not be opened, indicating severe memory pressure rather than simple slowness. Grafana itself became unreachable during the incident, which revealed an important limitation: monitoring hosted on the same machine it watches cannot report on that machine's own crash. Resilient observability generally requires monitoring to live on separate infrastructure. The situation was resolved with a forced restart of the VM from the GCP console (stop and start, with no data lost since the disk persists).

Cleanup:
```bash
sudo /usr/local/bin/k3s-uninstall.sh
```
Available memory returned to 377Mi after uninstalling, compared to 104Mi right after the crash, confirming that k3s had kept consuming resources even after the initial crash.

Resilience under real conditions: after the crash and the full VM restart, all four Docker Compose containers (wireguard, node-exporter, prometheus, grafana) came back up automatically with no manual intervention, thanks to `restart: unless-stopped`. This provided concrete confirmation, rather than a theoretical assumption, that the Compose stack holds up under a real failure.

### Conclusion
Kubernetes, even in its lightweight k3s form, is not viable on an e2-micro VM (1GB RAM) once it is already running WireGuard and the full monitoring stack. This is not a failure of the project; it is a technical conclusion reached through an actual test rather than a theoretical assumption.

### What would be required for it to work
A VM with at least 2GB of RAM would be needed, which means stepping outside the e2-micro free tier, and ideally several nodes, since Kubernetes is designed to tolerate node failure and balance load across a cluster. A single-node cluster only uses a small fraction of what Kubernetes is built for.

---

## End of version 1

This is everything that was done for the first version: a working WireGuard VPN on a cloud server, hardened, running in Docker, and monitored with Prometheus and Grafana. Kubernetes was tested but not kept.

The next version will continue below, starting with block 9.
