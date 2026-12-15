# Playing Deepwild together over the internet

The host is the player whose world everyone joins. Friends join with the
host's address in the main menu ("Host address" box, then Join).

## 0. The easiest way: join codes (version 2.2 and later)

With a Deepwild relay server running (see `relay/README.md`; free on Oracle
Cloud), nothing needs to change on any router or phone:

1. Everyone puts the relay server's address in **Settings > Multiplayer >
   Join-code server** (once).
2. The host opens their world, presses Esc and chooses **Open to others**.
   The pause menu shows **"Friends anywhere join with code: K7Q2MX"**.
3. Friends type the code in the title screen's **Join code or address** box
   and press Join.

This works through home routers and through mobile networks that share one
address, because both games connect out to the relay.

## 1. Without a relay: let the game open the router

1. The host opens their world, presses Esc and chooses **Open to others**.
2. The game asks the home router to let game traffic in (UDP port 24680).
   After a few seconds the pause menu shows one of these:
   * **"Over the internet, friends join with: 39.x.x.x:24680"**: done.
     Send that address to your friends; they type it in the Host address
     box and press Join.
   * **"Your router did not answer..."** or **"...would not open port..."**:
     turn on UPnP in the router's settings and try again, or open the port by
     hand (step 2), or use a VPN app (step 3).
   * **"...your internet provider shares one address..."**: many mobile and
     some home connections in Pakistan work this way. Opening ports cannot
     help there: use a VPN app (step 3).

## 2. Opening the port by hand (home broadband)

In the router's settings page (often http://192.168.1.1 or
http://192.168.0.1, user name and password on a sticker under the router),
find "Port forwarding" or "Virtual server" and add:

* Port: 24680, protocol: UDP
* To: the host computer's address (the pause menu shows it after "On your
  network, others join with")

Friends then join with the host's public address (search "what is my IP"
on the host computer) followed by `:24680`.

## 3. A free VPN app (works everywhere, phones too)

Tailscale puts your devices on one private network over the internet.

1. Everyone installs **Tailscale** (Windows: tailscale.com/download;
   Android: Play Store) and signs in.
2. The host shares their computer with friends from the Tailscale admin
   page ("Share" next to the computer), or everyone signs in with the same
   account.
3. The host's Tailscale address starts with 100. (shown in the Tailscale
   app). Friends type that address in Deepwild's Host address box and press
   Join.

## Fighting

Players can hit each other (swords, fists and arrows). The host can switch
this off in the pause menu ("Players can hurt each other") or with the chat
command `/pvp off`.
