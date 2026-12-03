# GitHub repo metadata (paste into the repo's "About" / settings on GitHub)

## Short description (About field, <= 350 chars)
HA Tailscale Serve pair on Proxmox: clone your serve map into an Alpine LXC and front both nodes with a round-robin/failover HAProxy VIP. Configs, verified runbook, failover tests, and an e-book. No secrets.

## Topics
tailscale, proxmox, lxc, alpine-linux, haproxy, high-availability, failover, homelab, reverse-proxy, self-hosted

## Longer description (optional, for the top of README or repo description box)
A tailnet node is a single point of failure for `tailscale serve`. This project runs the identical 16-port serve map on two nodes — dietpi-21 (100.95.215.85) and a new Alpine LXC `ts-ha` on Proxmox (100.74.9.48) — and puts an HAProxy VIP (192.168.10.171) in front with round-robin balancing and TCP health checks, so if either node dies the other serves everything. Includes the exact build commands, the SNI/health-check gotchas that cost real time, reboot-survival and both-direction failover test results, and a sanitized e-book walkthrough. No keys, tokens, or passwords in this repo.
