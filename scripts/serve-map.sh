#!/bin/sh
# ts-ha CT serve map (tailscale 1.98: positional target)
set -x
tailscale serve --bg --https=443 --set-path=/ http://192.168.10.21:8222
tailscale serve --bg --https=2283 --set-path=/ http://192.168.10.12:2283
tailscale serve --bg --https=2342 --set-path=/ http://192.168.10.18:2342
tailscale serve --bg --https=3004 --set-path=/ http://192.168.10.12:3004
tailscale serve --bg --https=3333 --set-path=/ http://192.168.10.12:3333
tailscale serve --bg --https=4443 --set-path=/ https+insecure://192.168.10.140:443
tailscale serve --bg --https=4500 --set-path=/ http://192.168.10.14:4500
tailscale serve --bg --https=4533 --set-path=/ http://192.168.10.14:4533
tailscale serve --bg --https=8006 --set-path=/ https+insecure://192.168.10.11:8006
tailscale serve --bg --https=8007 --set-path=/ https+insecure://192.168.10.101:8006
tailscale serve --bg --https=8008 --set-path=/ http://192.168.10.11:8008
tailscale serve --bg --https=8080 --set-path=/ http://192.168.10.12:80
tailscale serve --bg --https=8081 --set-path=/ http://192.168.10.21:8081
tailscale serve --bg --https=8097 --set-path=/ http://192.168.10.21:8096
tailscale serve --bg --https=9443 --set-path=/ http://192.168.10.14:9002
tailscale serve --bg --https=10443 --set-path=/ http://192.168.10.21:9000
