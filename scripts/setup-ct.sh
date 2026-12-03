#!/bin/sh
set -x
grep -q community /etc/apk/repositories || echo "https://dl-cdn.alpinelinux.org/alpine/v3.24/community" >> /etc/apk/repositories
apk update
apk add tailscale
rc-update add tailscaled default
rc-service tailscaled start
sleep 3
tailscale up --authkey="$(cat /root/authkey.txt)" --hostname=ts-ha --accept-dns=false --accept-routes=false
rm -f /root/authkey.txt
tailscale ip -4
sh /root/serve.sh
tailscale serve status
