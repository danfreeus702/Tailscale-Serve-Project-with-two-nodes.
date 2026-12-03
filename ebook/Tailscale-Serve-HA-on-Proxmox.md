# Tailscale Serve HA on Proxmox: Build a Failover Reverse-Proxy Pair with an Alpine LXC

**A practical homelab field guide** — clone your Tailscale Serve gateway into a Proxmox container, put both behind a round-robin/failover HAProxy VIP, and prove it survives reboots and node failure.

*Built and verified on a real home lab: Proxmox VE 9.3 (pve .11) + DietPi (.21), Tailscale tailnet `*.tailba795.ts.net`, HAProxy 3.0.*

---

## Chapter 1 — Why this design

Tailscale Serve lets any tailnet node publish local services at `https://<node>.tail<net>.ts.net:PORT`. One node = one single point of failure. The fix is not exotic: run the *same* serve map on two nodes and put a load balancer in front.

The catch we discovered in practice: **a ts.net name belongs to exactly one node**. You cannot point two nodes at the same URL. So the HA pattern is:

- Node A and Node B each run the identical 16-port serve map (their own ts.net names).
- A VIP on the hypervisor load-balances across both with health checks — one LAN entry, round-robin when both are up, full takeover when one dies.
- Tailnet clients use either node's ts.net URL directly (both work; apps can hold both as failover URLs).

## Chapter 2 — The pieces

| Piece | Role | In our build |
|---|---|---|
| dietpi-21 (.21) | Existing serve node (Node A) | 100.95.215.85, 16 serve ports |
| CT 306 "ts-ha" on pve .11 | Clone (Node B) | Alpine 3.24 LXC, 192.168.10.170, 100.74.9.48 |
| HAProxy on pve .11 | RR + failover LB | VIP 192.168.10.171, stats :8404 |
| ha-vip.service | Keeps the VIP on vmbr0 across reboots | systemd oneshot |

## Chapter 3 — Building the container

Key facts that cost us time, so you don't repeat them:

1. **Unprivileged LXC + TUN**: add `features: nesting=1,keyctl=1` plus
   `lxc.cgroup2.devices.allow: c 10:200 rwm` and `lxc.mount.entry: /dev/net/tun dev/net/tun none bind,create=file`.
2. **Alpine's tailscale package ships no init script** — drop in a 6-line OpenRC unit, `rc-update add tailscaled default`.
3. **Joining the tailnet**: mint a *reusable* `tskey-auth-` key through the Tailscale API using a `tskey-api-` token (`POST /api/v2/tailnet/<tailnet>/keys`). Two gotchas: `tag:server` may be rejected by your token, and the `description` field rejects parentheses. Use the key once, then delete the file. Never commit keys.
4. **Serve syntax differs by version**: on tailscale 1.98 the proxy target is *positional* (`tailscale serve --bg --https=8081 http://192.168.10.21:8081`); newer versions accept `--proxy=`. Check `tailscale serve --help` on the node.

The serve map is cloned from the source node with one rewrite: `127.0.0.1` backends become the source node's LAN IP (a container cannot reach another host's loopback). Serve config lives in `tailscaled.state`, so it **survives container reboots** — verified: `pct reboot 306` brought back all 16 entries.

## Chapter 4 — The load balancer (the subtle part)

HAProxy frontends terminate TLS on the VIP with a self-signed cert; backends re-encrypt to each node's 100.x IP. Three non-obvious rules:

1. **Serve only completes TLS when SNI equals the node's ts.net name.** A raw `100.x` IP gets `TLS alert 80 (internal error)`. So every backend line needs `ssl verify none sni str(<node>.tail...ts.net)`.
2. **HAProxy's `sni` is data-path only.** Health checks did an SNI-less handshake and failed (`L6RSP / SSL handshake failure`) even with `check-sni` on HAProxy 3.0.11. The fix: `no-check-ssl check` — plain TCP checks (node up/down), SSL+SNI on the data path.
3. **Port conflicts on the LB host**: pveproxy binds `*:8006`, another service `*:8008` on the hypervisor, so the VIP cannot take those two ports. Exclude them; serve them via the ts.net names only.

Resulting backend pattern per port:

```
backend be_8081
  mode http
  balance roundrobin
  server s21  100.95.215.85:8081 ssl verify none sni str(dietpi-21.tailba795.ts.net) no-check-ssl check inter 2s fall 3 rise 2
  server s306 100.74.9.48:8081   ssl verify none sni str(ts-ha.tailba795.ts.net)       no-check-ssl check inter 2s fall 3 rise 2
```

## Chapter 5 — Proving it works

- **Round-robin**: hit the VIP 8 times, read the stats CSV — sessions split across both servers (we saw 12/10).
- **Failover A→B**: stop tailscaled on the CT → `s306 DOWN (L4TOUT)` after ~6 s, VIP keeps returning 200 via Node A.
- **Failover B→A**: stop tailscaled on .21 → `s21 DOWN`, VIP still 200/302 via the CT. Restart → 28/28 backends UP.
- **Reboot survival**: reboot the CT — same tailnet IP, all 16 serve entries, LB sees it UP. Host side survives via enabled systemd units (`haproxy`, `ha-vip`) and `onboot: 1` on the CT. Lock the host configs with `chattr +i` (in-CT `chattr` is EPERM in unprivileged LXC; `/etc/pve/lxc/306.conf` must stay writable because pve updates its metadata).

## Chapter 6 — Hardening and honest limitations

- Serve maps are **tailnet-only** by default — keep it that way; do not add `funnel` for internal dashboards.
- Services bound to `127.0.0.1` on the source node (Portainer :9000, Vaultwarden :8222) are unreachable from the clone. Republish them on the node's LAN IP (`-p 192.168.10.21:9000:9000`) for true HA — do not use `0.0.0.0`.
- The VIP cert is self-signed: distribute `ha.pem`'s CA or accept the warning; the ts.net URLs get real Tailscale certs per node.
- If an upstream host is down (e.g. PhotoPrism on .18), both nodes return 502 for that port — that's the app being down, not the LB.
- Rotate auth keys: reusable keys are standing invitations. Mint short-lived, single-purpose keys and delete after use.

## Chapter 7 — Repo layout and rebuild

The GitHub-ready tree contains only sanitized configs and scripts: `config/haproxy.cfg`, `config/ha-vip.service`, `config/tailscaled.init`, `scripts/setup-ct.sh`, `scripts/serve-map.sh`, `docs/runbook.md`, and this manuscript. No keys, no passwords — those live in the private vault (`07_References`), never in the repo. Rebuild from scratch with the README's four-step deploy; verify with Chapter 5's tests.

---

*Written from a real deployment on 2026-12-03. All commands shown were executed and their outputs verified.*
