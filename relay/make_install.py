#!/usr/bin/env python3
"""Builds install.sh: one script that carries the relay inside it, so a fresh
server needs only that one paste. Run after changing deepwild_relay.py."""
import pathlib
here = pathlib.Path(__file__).parent
relay = (here / "deepwild_relay.py").read_text()
assert "DEEPWILD_RELAY_EOF" not in relay
script = f'''#!/bin/bash
# Deepwild relay server installer (Ubuntu/Debian). Paste this whole file
# into the server's terminal. It installs the relay as a service that starts
# on boot and restarts itself if it ever stops, and opens UDP port 24680.
set -e
PORT=24680
sudo mkdir -p /opt/deepwild-relay
sudo tee /opt/deepwild-relay/deepwild_relay.py > /dev/null <<'DEEPWILD_RELAY_EOF'
{relay}DEEPWILD_RELAY_EOF
sudo useradd --system --no-create-home --shell /usr/sbin/nologin deepwild 2>/dev/null || true
sudo tee /etc/systemd/system/deepwild-relay.service > /dev/null <<EOF
[Unit]
Description=Deepwild relay server (join codes)
After=network-online.target
Wants=network-online.target

[Service]
User=deepwild
ExecStart=/usr/bin/python3 /opt/deepwild-relay/deepwild_relay.py --port $PORT
Restart=always
RestartSec=3

[Install]
WantedBy=multi-user.target
EOF
# Open the port in the server's own firewall (Oracle's Ubuntu images block
# everything but SSH with iptables; other providers often use ufw).
if command -v ufw > /dev/null && sudo ufw status | grep -q "Status: active"; then
  sudo ufw allow $PORT/udp
fi
if sudo iptables -L INPUT -n 2>/dev/null | grep -q "REJECT"; then
  sudo iptables -C INPUT -p udp --dport $PORT -j ACCEPT 2>/dev/null || \\
    sudo iptables -I INPUT 1 -p udp --dport $PORT -j ACCEPT
  if command -v netfilter-persistent > /dev/null; then sudo netfilter-persistent save; fi
fi
sudo systemctl daemon-reload
sudo systemctl enable --now deepwild-relay
sudo systemctl restart deepwild-relay
sleep 1
sudo systemctl --no-pager status deepwild-relay | head -5
echo
echo "Deepwild relay is running on UDP port $PORT."
echo "This server's public address: $(curl -s -4 https://api.ipify.org || echo '(see your provider page)')"
echo "Put that address in Deepwild: Settings, Multiplayer, Join-code server."
'''
(here / "install.sh").write_text(script)
print("wrote install.sh")
