# Deepwild relay server (join codes)

Lets friends anywhere join your world with a 6-letter code, like
`K7Q2MX`, with no router settings, port forwarding or VPN. It works on
mobile data too.

## Why it is needed

At home, your router hides your devices from the internet, and many
Pakistani mobile and broadband providers share one public address between
many homes. So a friend's game can't reach yours directly. Minecraft has the
same problem and solves it with Microsoft's servers in the middle. This relay
is Deepwild's server in the middle: both players' games connect *out* to it
(which always works), and it passes the game's packets between them.

The relay is tiny: one Python file, no database, no extra packages. A free
or $4-6 a month server runs it easily. It only forwards packets; the world
still lives on the host's device.

## Where to host it (always on)

| Option | Cost | Notes |
|---|---|---|
| **Oracle Cloud Always Free** (recommended) | Free, no time limit | Pick **UAE East (Dubai)** or **India West (Mumbai)** as the home region when signing up: closest to Pakistan, so the lowest lag. Needs a card for identity checks (not charged). Free shape: VM.Standard.E2.1.Micro or Ampere A1. |
| DigitalOcean (Bangalore) or Vultr (Mumbai) | About $4-6/month | Simplest sign-up; pick the smallest Ubuntu server. |
| Hetzner (Germany/Finland) | About EUR 4/month | Cheap but far away: about 150 ms lag from Pakistan. |

Don't use web-app hosts (Vercel, Netlify, Render, Railway, Heroku): they only
carry web traffic, and the game needs UDP.

## Setting it up (Oracle Cloud, about 20 minutes)

1. Sign up at **cloud.oracle.com/free**. Home region: Dubai or Mumbai
   (this can't be changed later; free servers only run there).
2. Menu > Compute > Instances > **Create instance**.
   * Image: **Canonical Ubuntu** (22.04 or 24.04).
   * Shape: anything marked "Always Free-eligible"
     (VM.Standard.E2.1.Micro is plenty).
   * Networking: keep "Assign a public IPv4 address" on.
   * SSH keys: "Generate a key pair for me", and **download the private key**.
   * Create. Wait until it says Running and note the **Public IP address**.
3. Open the game port in Oracle's network firewall:
   instance page > the subnet link > Security > the "Default Security List" >
   **Add Ingress Rules**:
   * Source CIDR `0.0.0.0/0`, IP Protocol **UDP**, Destination port `24680`.
4. Connect to the server: on the instance page press **Launch Cloud Shell
   connection** (or from Windows PowerShell:
   `ssh -i path\to\the-key.key ubuntu@PUBLIC_IP`).
5. Paste the whole of [`install.sh`](install.sh) into that terminal and press
   Enter. It installs the relay as a service that starts on boot and restarts
   itself, opens the port in the server's own firewall, and prints the
   server's public address.
6. In Deepwild on every device: **Settings > Multiplayer > Join-code server**:
   type the server's public address (for example `141.147.10.20`).
   (Once you send that address, the next game version can have it built in,
   so nobody needs to type it.)

DigitalOcean / Vultr: create the smallest Ubuntu server, use its web
"Console" button, paste `install.sh`. Their firewalls are open by default.

## Playing

* **Host:** open your world, Esc > **Open to others**. The pause menu shows
  "Friends anywhere join with code: K7Q2MX". The same world keeps the same
  code next time.
* **Friend:** title screen > type the code in **Join code or address** >
  Join.
* LAN addresses still work as before on the same Wi-Fi.

## Looking after it

* Status: `sudo systemctl status deepwild-relay`
* Live log (rooms opened, players joining): `sudo journalctl -u deepwild-relay -f`
* Restart: `sudo systemctl restart deepwild-relay`
* Update after a new version: paste the new `install.sh` again.

Rooms close 30 seconds after the host leaves. Up to 16 players per room.
A wrong code more than 12 times a minute from one address is refused for a
minute, so codes can't be guessed.

## Running it by hand (testing)

```
python3 deepwild_relay.py --port 24680
```

`install.sh` is generated from `deepwild_relay.py` by `make_install.py`;
run that after changing the relay.
