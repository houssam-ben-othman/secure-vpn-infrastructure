# Security review

I reviewed my own project as if it were someone else's. This page lists what I found, why it mattered, and how I fixed it.

| # | Problem | Risk | Fix | Details |
|---|---|---|---|---|
| 1 | The server private key was inside the Docker image | Anyone with the image could impersonate my server and try to redirect the traffic to their own | The key is mounted at runtime, read-only, and was replaced | [PR 1](https://github.com/houssam-ben-othman/secure-vpn-infrastructure/pull/1) |
| 2 | The VPN stayed active after the container stopped | I could believe the VPN was off while it still accepted connections | A script closes the VPN when the container stops | [PR 2](https://github.com/houssam-ben-othman/secure-vpn-infrastructure/pull/2) |
| 3 | Monitoring listened on all network interfaces | One firewall mistake would have shown details about my server, useful to prepare an attack | Grafana is reachable only through the VPN, the other tools only from the server | [PR 3](https://github.com/houssam-ben-othman/secure-vpn-infrastructure/pull/3) |
| 4 | Images used the `latest` tag | The software could change without my decision | Versions are pinned | [PR 4](https://github.com/houssam-ben-othman/secure-vpn-infrastructure/pull/4) |
| 5 | Nothing checked my changes | A human error could publish a key | A CI looks for secrets and blocks the merge if it fails | [PR 6](https://github.com/houssam-ben-othman/secure-vpn-infrastructure/pull/6) (test) |
| 6 | The pinned Grafana version had a critical flaw (CVE-2026-142621) | Someone with a simple Grafana account could crash Grafana, or possibly run code through it | Grafana is updated to 13.2.9 in the project | [PR 17](https://github.com/houssam-ben-othman/secure-vpn-infrastructure/pull/17) |

## How I tested the CI

I opened a pull request with a fake private key.

The CI failed, and GitHub blocked the merge:

![Merge blocked](screenshots/ci-merge-blocked.PNG)

The logs show why. The CI found the key and hid its value:

![Secret detected](screenshots/ci-secret-detected.png)

## Known limits

- The CI only finds secrets it can recognize. In my first test, a fake key full of symbols went unnoticed, because it did not look like a real WireGuard key.
- The CI does not look inside Docker images. It would not have found problem 1.
- Everything runs on one small server. If it stops, the VPN and the monitoring stop too.
- Pinned versions do not update themselves, and nothing warns me when a new flaw is found. My next step is to add Dependabot, which proposes new versions.
