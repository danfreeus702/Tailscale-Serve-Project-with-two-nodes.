# tailscale-serve-ha

High-availability Tailscale Serve pair on a Proxmox LXC container, fronted by a
round-robin / failover HAProxy VIP on the hypervisor.

Built 2026-12-03 on the homelab (pve .11, dietpi-21 .21). No secrets in this repo —
auth keys and passwords live in the private Obsidian vault (07_References), never here.

## Architecture

    LAN clients ──> VIP 192.168.10.171:PORT (HAProxy on pve .11, TLS-terminated)
                        │ balance roundrobin, TCP health checks (inter 2s fall 3 rise 2)
                        ├─> s21  100.95.215.85  dietpi-21.tailba795.ts.net  (dietpi .21)
                        └─> s306 100.74.9.48    ts-ha.tailba795.ts.net      (Alpine CT 306 on .11)

Each node runs `tailscale serve` with an identical 16-port map proxying to LAN
backends. If one node is down, HAProxy sends everything to the other.
Tailnet clients can also use either node URL directly:
`https://dietpi-21.tailba795.ts.net:PORT` or `https://ts-ha.tailba795.ts.net:PORT`.

## Files

- `config/haproxy.cfg` — LB config: 14 frontends on the VIP (TLS, self-signed cert),
  round-robin backends with `ssl verify none sni str(<node>) no-check-ssl check`.
  Ports 8006/8008 are excluded (the pve host wildcard-binds them: pveproxy etc.).
  Stats: http://192.168.10.171:8404/stats
- `config/ha-vip.service` — systemd oneshot that adds 192.168.10.171/32 to vmbr0 at boot.
- `config/tailscaled.init` — OpenRC init for tailscaled (Alpine package ships none).
- `scripts/setup-ct.sh` — run inside the CT: installs tailscale, starts tailscaled,
  `tailscale up --authkey=$(cat /root/authkey.txt)` (key supplied out-of-band, deleted after).
- `scripts/serve-map.sh` — applies the 16 `tailscale serve --bg --https=PORT` rules
  (127.0.0.1 backends rewritten to the source node's LAN IP).
- `docs/runbook.md` — full build/verify/test runbook.
- `ebook/` — e-book manuscript of the whole process.

## Gotchas (learned the hard way)

- `tailscale serve` only completes TLS when SNI = the node's ts.net name; raw 100.x IP
  gets TLS alert 80. HAProxy backends must use `sni str(<node.tail...ts.net>)`.
- HAProxy `sni` is data-path only; health checks need `no-check-ssl` (plain TCP) —
  `check-sni` still failed the handshake on HAProxy 3.0.11.
- Unprivileged LXC needs `features: nesting=1,keyctl=1` +
  `lxc.cgroup2.devices.allow: c 10:200 rwm` + `lxc.mount.entry: /dev/net/tun ...`.
- Auth: mint a reusable `tskey-auth-` via the Tailscale API (POST /api/v2/tailnet/<t>/keys
  with a `tskey-api-` token; description must not contain parentheses). Never commit keys.
- Services bound to 127.0.0.1 on the source node are not reachable from the clone —
  republish them on the node's LAN IP for true HA.

## Deploy (fresh host)

1. `pct create <id> local:vztmpl/alpine-3.24-default_*.tar.xz --unprivileged 1 \
   --features nesting=1,keyctl=1 --rootfs local-lvm:8 --net0 name=eth0,bridge=vmbr0,gw=<gw>,ip=<ip>/24,type=veth \
   --nameserver <dns> --onboot 1 --hostname ts-ha` then append the two TUN lines to the conf.
2. Push an auth key, `setup-ct.sh`, `serve-map.sh`; run setup; run serve-map.
3. On the pve host: `apt install haproxy`, generate self-signed cert into
   `/etc/haproxy/certs/ha.pem`, install `haproxy.cfg` + `ha-vip.service`, enable both.
4. Verify: HAProxy stats all UP; kill one node's tailscaled → VIP still 200 via the other.
