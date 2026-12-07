# Runbook — Tailscale Serve HA pair (pve .11 + dietpi .21), built 2026-12-03

## Result
- CT 306 `ts-ha` on pve .11: Alpine 3.24, unprivileged, 192.168.10.170/24 (vmbr0, gw 192.168.10.140), tailnet 100.74.9.48, URLs `https://ts-ha.tailba795.ts.net:PORT`.
- dietpi-21 unchanged: 100.95.215.85, `https://dietpi-21.tailba795.ts.net:PORT`.
- HAProxy on pve .11, VIP 192.168.10.171 — `https://192.168.10.171:PORT` = round-robin + failover across both nodes. Stats: `http://192.168.10.171:8404/stats`.

## Port map (identical on both nodes)
443→192.168.10.21:8222, 2283→192.168.10.12:2283, 2342→192.168.10.18:2342, 3004→192.168.10.12:3004,
3333→192.168.10.12:3333, 4443→https+insecure://192.168.10.140:443, 4500→192.168.10.14:4500,
4533→192.168.10.14:4533, 8006→https+insecure://192.168.10.11:8006, 8007→https+insecure://192.168.10.101:8006,
8008→192.168.10.11:8008, 8080→192.168.10.12:80, 8081→192.168.10.21:8081, 8097→192.168.10.21:8096,
9443→192.168.10.14:9002, 10443→192.168.10.21:9000.
VIP exposes all except 8006/8008 (host wildcard-binds those ports on .11 — use ts.net names for them).

## Build steps (what was actually run)
1. Mint reusable auth key via Tailscale API (token from private notes):
   `POST https://api.tailscale.com/api/v2/tailnet/tailba795.ts.net/keys`
   body `{"description":"ts-ha-ct306","capabilities":{"devices":{"create":{"reusable":true,"ephemeral":false}}},"expirySeconds":7776000}`
   (tags `tag:server` rejected by this token; description must avoid parentheses.)
2. `pct create 306 local:vztmpl/alpine-3.24-default_20261105_amd64.tar.xz --arch amd64 --cores 1 --memory 512 --swap 0 --hostname ts-ha --ostype alpine --rootfs local-lvm:8 --unprivileged 1 --features nesting=1,keyctl=1 --net0 name=eth0,bridge=vmbr0,firewall=1,gw=192.168.10.140,ip=192.168.10.170/24,type=veth --nameserver 192.168.10.140 --onboot 1 --password <pw>`
   then append to `/etc/pve/lxc/306.conf`:
   `lxc.cgroup2.devices.allow: c 10:200 rwm` and `lxc.mount.entry: /dev/net/tun dev/net/tun none bind,create=file`
3. `pct start 306`; push ssh pubkey to /root/.ssh/authorized_keys, authkey to /root/authkey.txt, scripts to /root/.
4. In CT: install tailscale (`apk add tailscale`, community repo), install `config/tailscaled.init` as `/etc/init.d/tailscaled`, `rc-update add tailscaled default`, start it, then `tailscale up --authkey=$(cat /root/authkey.txt) --hostname=ts-ha --accept-dns=false --accept-routes=false` (then delete the key file), then `sh /root/serve.sh`.
5. On pve host: `apt-get install -y haproxy`; self-signed cert → `/etc/haproxy/certs/ha.pem` (SAN IP:192.168.10.171, DNS:ha.internal); install `config/haproxy.cfg`; `config/ha-vip.service` → `/etc/systemd/system/`, enable+start; `ip addr add 192.168.10.171/32 dev vmbr0`; `systemctl enable --now haproxy`.
6. Lock down: `chattr +i /etc/haproxy/haproxy.cfg /etc/haproxy/certs/ha.pem /etc/systemd/system/ha-vip.service` (in-CT chattr is EPERM in unprivileged LXC — host files only; `/etc/pve/lxc/306.conf` left writable because pve updates its meta on start).

## Verification (all passed 2026-12-03)
- CT serve status: 16 entries. After `pct reboot 306`: still 16 entries, same tailnet IP, haproxy both UP → configs survive reboot.
- Round-robin: be_8081 stot split 12/10 across s21/s306.
- Failover both directions: stopped tailscaled on CT 306 → s306 DOWN (L4TOUT), VIP still 200 via s21. Stopped tailscaled on .21 → s21 DOWN, VIP still 200/302 via s306. Restored → 28/28 UP, .21 serve back to 16.
- VIP spot checks: 443/2283/3004/4443/4500/8007/8080/8081/9443/10443 → 200; 4533/8097 → 302; 3333 → 502 (upstream .12:3333 down, same on both nodes).

## Known limitations
- ts.net names are per-node → no single tailnet-side URL; the VIP is the single LAN entry. Tailnet clients: use both node names as failover URLs.
- 443 (vaultwarden :8222) and 10443 (portainer :9000) are 127.0.0.1-bound on .21 → only .21 can serve them. Republish on .21 with `-p 192.168.10.21:8222:80` / `-p 192.168.10.21:9000:9000` for full HA.
- 2342 (photoprism .18) down until .18 is powered on.

## Jellyfin port split (fixed 2026-12-07)
Jellyfin's Kestrel cannot bind `0.0.0.0:8097` on .21 because `tailscaled` already holds `100.95.215.85:8097`
(the tailnet-facing HTTPS listener for the serve entry). Wildcard-vs-specific binds conflict on the same port
even with `SO_REUSEADDR` — only `SO_REUSEPORT` on both sides would work, which Kestrel does not set.

Layout in effect:
- Jellyfin Kestrel listens on **`0.0.0.0:8096`** (`InternalHttpPort` in `/etc/jellyfin/network.xml`).
  `PublicHttpPort` stays `8097` so clients advertise the familiar port.
- `socat` forwarder `jf8097-forward.service` binds **`192.168.10.21:8097`** → `127.0.0.1:8096`, so LAN clients
  keep using `http://192.168.10.21:8097`. It binds the specific IP, not the wildcard, so it does not
  conflict with `tailscaled` on `100.95.215.85:8097`.
- Tailscale serve entry on both nodes proxies the tailnet `:8097` port to `.21:8096`.

Do not move Jellyfin back to `:8097` — it will crash-loop on start with
`AddressInUseException: Failed to bind to address http://0.0.0.0:8097`.

## Post-repair verification (2026-12-07)
- Rebooted .21: `systemctl --failed` → 0 units. jellyfin, mariadb, tailscaled, jf8097-forward all active.
- `http://192.168.10.21:8097/System/Info/Public` → 200; `/web/index.html` → 200.
- `https://dietpi-21.tailba795.ts.net:8097/web/` → 200 via the tailnet serve entry.
- `https://192.168.10.171:8097/...` (VIP) → 200; `be_8097` backends s21 + s306 both UP.
- Failover: stopped `tailscaled` on CT 306 → VIP still served 200 via s21 (one 504 while HAProxy's
  `fall 3` check window elapsed). Restarted → both backends UP, 200s across repeated hits.

## Other repairs on .21 (2026-12-07)
- `mariadb.service` was failing: `/var/lib/mysql` symlinked to `/mnt/dietpi_userdata/mysql`, which does not
  exist. Real datadir is on the external HDD. Repointed the symlink to
  `/mnt/2575987f-778e-4b17-aa52-77697c6d8b5a_/dietpi_userdata/mysql` (236 MB of live data, mysql:mysql).
  MariaDB now starts cleanly.
- `ifup@eth0.service` was failing with `RTNETLINK answers: File exists`: `/etc/network/interfaces` does
  `source interfaces.d/*`, and a leftover backup file `eth0.conf.bak-jumbo-*` in that directory defined a
  **second** `iface eth0 inet static` stanza, so ifup configured the same address twice.
  Fix: moved backups to `/etc/network/backups/` (never leave `*.conf*` in `interfaces.d/`).
  Also `JELLYFIN_WEB_OPT`/webroot: Jellyfin 12.x expects web assets at the data dir, so
  `/var/lib/jellyfin/wwwroot` is now a symlink to `/usr/share/jellyfin/web`.
