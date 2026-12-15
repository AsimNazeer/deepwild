#!/bin/bash
# Deepwild relay server installer (Ubuntu/Debian). Paste this whole file
# into the server's terminal. It installs the relay as a service that starts
# on boot and restarts itself if it ever stops, and opens UDP port 24680.
set -e
PORT=24680
sudo mkdir -p /opt/deepwild-relay
sudo tee /opt/deepwild-relay/deepwild_relay.py > /dev/null <<'DEEPWILD_RELAY_EOF'
#!/usr/bin/env python3
"""Deepwild relay server: lets friends join a world with a short code.

Why it exists: a host behind a home router (or a mobile network that shares
one address between many homes) cannot be reached from the internet. Both
the host and the joiners CAN always reach a server with a public address, so
this server sits in the middle and passes the game's UDP packets along,
the same way Minecraft's Realms/Xbox servers do.

The game itself is unchanged: on each device a small "link" (RelayLink in the
game) wraps the game's own packets and sends them here.

Wire format (UDP). Every packet starts with b"DWR1" and one type byte:
  H [code6]       host -> relay: open a room (optionally asking for a code)
                   or keep it alive. Relay answers C code6.
  J code6         joiner -> relay: join a room. Relay answers A, or E text.
  D payload       joiner -> relay: game data for the host.
  D id2 payload   relay <-> host: game data to/from joiner `id` (uint16, big endian).
  D payload       relay -> joiner: game data from the host.
  X id2           relay -> host: joiner left;  host -> relay: drop joiner.
  P               keep-alive; relay answers P.
  E text          relay -> anyone: error (room not found, full, ...).

Run:  python3 deepwild_relay.py [--port 24680]
Needs only Python 3.8+ (no extra packages). Open UDP port 24680 in the
server's firewall.
"""
import argparse
import asyncio
import logging
import secrets
import signal
import struct
import time

MAGIC = b"DWR1"
CODE_ALPHABET = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"  # no 0/O, 1/I
CODE_LEN = 6
ROOM_TIMEOUT = 30.0        # host silent this long -> room closed
JOINER_TIMEOUT = 30.0      # joiner silent this long -> dropped
MAX_JOINERS_PER_ROOM = 16
MAX_ROOMS = 2000
MAX_ROOMS_PER_IP = 6
MAX_PACKET = 4096
BAD_JOINS_PER_MIN = 12     # wrong codes allowed per IP per minute
RESERVED_CODE_SECONDS = 600  # a closed room's code stays reserved for its host IP

log = logging.getLogger("relay")


def valid_code(c: str) -> bool:
    return len(c) == CODE_LEN and all(ch in CODE_ALPHABET for ch in c)


class Room:
    __slots__ = ("code", "host", "seen", "joiners", "by_addr", "next_id")

    def __init__(self, code, host):
        self.code = code
        self.host = host
        self.seen = time.monotonic()
        self.joiners = {}   # id -> [addr, last_seen]
        self.by_addr = {}   # addr -> id
        self.next_id = 1

    def new_id(self):
        for _ in range(65535):
            i = self.next_id
            self.next_id = self.next_id % 65535 + 1
            if i not in self.joiners:
                return i
        return 0


class Relay(asyncio.DatagramProtocol):
    def __init__(self):
        self.transport = None
        self.rooms = {}          # code -> Room
        self.host_rooms = {}     # host addr -> Room
        self.joiner_rooms = {}   # joiner addr -> Room
        self.reserved = {}       # code -> (host ip, until)
        self.bad_joins = {}      # ip -> [count, window_start]
        self.stats = {"in": 0, "out": 0, "bytes": 0}

    # ------------------------------------------------------------ helpers
    def send(self, data, addr):
        self.transport.sendto(MAGIC + data, addr)
        self.stats["out"] += 1

    def connection_made(self, transport):
        self.transport = transport

    def _rooms_of_ip(self, ip):
        return sum(1 for a in self.host_rooms if a[0] == ip)

    def _make_code(self, wanted, ip):
        now = time.monotonic()
        if wanted and valid_code(wanted) and wanted not in self.rooms:
            res = self.reserved.get(wanted)
            if res is None or res[0] == ip or res[1] < now:
                return wanted
        for _ in range(100):
            c = "".join(secrets.choice(CODE_ALPHABET) for _ in range(CODE_LEN))
            if c not in self.rooms and c not in self.reserved:
                return c
        return None

    def _close_room(self, room, why):
        log.info("room %s closed (%s), %d joiners", room.code, why, len(room.joiners))
        self.rooms.pop(room.code, None)
        self.host_rooms.pop(room.host, None)
        for addr, _ in room.joiners.values():
            self.joiner_rooms.pop(addr, None)
            self.send(b"E" + b"The host has left", addr)
        self.reserved[room.code] = (room.host[0], time.monotonic() + RESERVED_CODE_SECONDS)

    def _drop_joiner(self, room, jid, tell_host):
        entry = room.joiners.pop(jid, None)
        if entry is None:
            return
        room.by_addr.pop(entry[0], None)
        self.joiner_rooms.pop(entry[0], None)
        if tell_host:
            self.send(b"X" + struct.pack(">H", jid), room.host)

    # ------------------------------------------------------------ packets
    def datagram_received(self, data, addr):
        self.stats["in"] += 1
        self.stats["bytes"] += len(data)
        if len(data) < 5 or len(data) > MAX_PACKET or data[:4] != MAGIC:
            return
        kind = data[4:5]
        body = data[5:]
        now = time.monotonic()

        if kind == b"D":
            room = self.host_rooms.get(addr)
            if room is not None:            # host -> one joiner
                if len(body) < 2:
                    return
                room.seen = now
                jid = struct.unpack(">H", body[:2])[0]
                entry = room.joiners.get(jid)
                if entry is not None:
                    self.send(b"D" + body[2:], entry[0])
                return
            room = self.joiner_rooms.get(addr)
            if room is not None:            # joiner -> host
                jid = room.by_addr[addr]
                room.joiners[jid][1] = now
                self.send(b"D" + struct.pack(">H", jid) + body, room.host)
            return

        if kind == b"P":
            room = self.host_rooms.get(addr)
            if room is not None:
                room.seen = now
            else:
                room = self.joiner_rooms.get(addr)
                if room is not None:
                    room.joiners[room.by_addr[addr]][1] = now
            self.send(b"P", addr)
            return

        if kind == b"H":
            room = self.host_rooms.get(addr)
            if room is None:
                if len(self.rooms) >= MAX_ROOMS or self._rooms_of_ip(addr[0]) >= MAX_ROOMS_PER_IP:
                    self.send(b"E" + b"The relay server is full, try again later", addr)
                    return
                if addr in self.joiner_rooms:
                    return
                wanted = body[:CODE_LEN].decode("ascii", "ignore").upper()
                code = self._make_code(wanted, addr[0])
                if code is None:
                    return
                room = Room(code, addr)
                self.rooms[code] = room
                self.host_rooms[addr] = room
                self.reserved.pop(code, None)
                log.info("room %s opened by %s:%d", code, addr[0], addr[1])
            room.seen = now
            self.send(b"C" + room.code.encode(), addr)
            return

        if kind == b"J":
            room = self.joiner_rooms.get(addr)
            if room is not None:            # repeated join: just confirm
                room.joiners[room.by_addr[addr]][1] = now
                self.send(b"A", addr)
                return
            if addr in self.host_rooms:
                return
            bad = self.bad_joins.get(addr[0])
            if bad is not None and now - bad[1] < 60 and bad[0] >= BAD_JOINS_PER_MIN:
                self.send(b"E" + b"Too many wrong codes, wait a minute", addr)
                return
            code = body[:CODE_LEN].decode("ascii", "ignore").upper()
            room = self.rooms.get(code)
            if room is None:
                if bad is None or now - bad[1] >= 60:
                    self.bad_joins[addr[0]] = [1, now]
                else:
                    bad[0] += 1
                self.send(b"E" + b"No game with that code is open right now", addr)
                return
            if len(room.joiners) >= MAX_JOINERS_PER_ROOM:
                self.send(b"E" + b"That game is full", addr)
                return
            jid = room.new_id()
            room.joiners[jid] = [addr, now]
            room.by_addr[addr] = jid
            self.joiner_rooms[addr] = room
            log.info("joiner %d -> room %s", jid, room.code)
            self.send(b"A", addr)
            return

        if kind == b"X":
            room = self.host_rooms.get(addr)
            if room is not None and len(body) >= 2:
                self._drop_joiner(room, struct.unpack(">H", body[:2])[0], False)
            elif addr in self.joiner_rooms:
                room = self.joiner_rooms[addr]
                self._drop_joiner(room, room.by_addr[addr], True)
            return

    # ------------------------------------------------------------ cleanup
    def sweep(self):
        now = time.monotonic()
        for room in list(self.rooms.values()):
            if now - room.seen > ROOM_TIMEOUT:
                self._close_room(room, "host silent")
                continue
            for jid, (addr, seen) in list(room.joiners.items()):
                if now - seen > JOINER_TIMEOUT:
                    self._drop_joiner(room, jid, True)
        for code, (_, until) in list(self.reserved.items()):
            if until < now:
                del self.reserved[code]
        for ip, (_, start) in list(self.bad_joins.items()):
            if now - start > 60:
                del self.bad_joins[ip]


async def main():
    ap = argparse.ArgumentParser(description="Deepwild relay server")
    ap.add_argument("--port", type=int, default=24680)
    ap.add_argument("--bind", default="0.0.0.0")
    ap.add_argument("--quiet", action="store_true")
    args = ap.parse_args()
    logging.basicConfig(level=logging.WARNING if args.quiet else logging.INFO,
                        format="%(asctime)s %(message)s")
    loop = asyncio.get_running_loop()
    transport, relay = await loop.create_datagram_endpoint(
        Relay, local_addr=(args.bind, args.port))
    log.info("Deepwild relay listening on UDP %s:%d", args.bind, args.port)
    stop = asyncio.Event()
    for s in (signal.SIGINT, signal.SIGTERM):
        try:
            loop.add_signal_handler(s, stop.set)
        except NotImplementedError:   # Windows
            pass
    last_report = time.monotonic()
    try:
        while not stop.is_set():
            try:
                await asyncio.wait_for(stop.wait(), timeout=5.0)
            except asyncio.TimeoutError:
                pass
            relay.sweep()
            if time.monotonic() - last_report > 600:
                last_report = time.monotonic()
                log.info("rooms %d, joiners %d, packets in %d out %d",
                         len(relay.rooms), len(relay.joiner_rooms),
                         relay.stats["in"], relay.stats["out"])
    finally:
        transport.close()


if __name__ == "__main__":
    asyncio.run(main())
DEEPWILD_RELAY_EOF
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
  sudo iptables -C INPUT -p udp --dport $PORT -j ACCEPT 2>/dev/null || \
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
