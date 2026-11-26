# amiga-tls-proxy

Installer, config and Amiga tuning that package two existing proxies on a Raspberry Pi (OS 64-bit, Debian 12 or 13, arm64, Pi 4) so old Amiga browsers can reach modern https sites. No proxy code of our own.

- Tier 1, rewrite (WebOne 0.19.0, port 8080): fetches https, serves plain http, rewrites https links to http, converts images to GIF at max 640 px wide and 256 colours.
- Tier 2, render (WRP 4.14.1, port 8081, optional `--render`): headless Chromium renders the page to a 640x480 16-colour GIF with an image map; clicks and form text go back to the Pi. Use it for pages tier 1 cannot show.

## Install (on the Pi, as root)

    sh install.sh [--render] [--port 8080] [--render-port 8081] [--front-port 8082] [--yes]
    sh install.sh --uninstall

Rerun is safe. The WebOne arm64 .deb is pinned to v0.19.0 (asset `webone.0.19.0.linux-arm64.deb`); WRP to 4.14.1 ; both debs are checked against a sha256 pinned in `install.sh` (WRP also against its upstream `checksums.txt`). WebOne needs the .NET 10 runtime; if `apt` cannot find it, add the Microsoft apt repo and rerun.

Config: `config/50-amiga.conf` goes to `/etc/webone.conf.d/` and survives WebOne upgrades. Each tweak is commented there.

Also installed: `amiga-gifconv` (a `convert` wrapper with a 20 s timeout, the workaround for the IBrowse 2.4 image bug), a systemd drop-in limiting WebOne memory, and a front door page on port 8082 (`/` explains the proxy, `/health` returns `ok`).

Uninstall: `sh install.sh --uninstall` removes the units, configs, wrapper, front page, both packages and the service user; imagemagick, chromium and dotnet stay.

## Client setup (plain HTTP proxy, host = Pi address, port 8080)

- IBrowse: Preferences, Network, Proxies, HTTP proxy.
- AWeb: Settings, Network, HTTP proxy.
- NetSurf: Preferences, Connection, HTTP proxy.

Menu names are from memory, UNVERIFIED. For tier 2 browse to `http://<pi>:8081/` instead.

Known problem: IBrowse 2.4 is rated "Bad" by WebOne (image conversion, upstream issue 13: later images cut off). IBrowse 3 has its own TLS and may not need this.

## Security

There is no allowlist (LAN only, by decision). The proxy decrypts https and downgrades it to http: keep it on a trusted LAN, never port-forward it.

## Licenses of packaged upstreams

- WebOne (atauenis/webone): custom BSD-style licence plus a clause that users of a service built on it "must be notified about traffic changes and possible security problems". install.sh prints that notice; keep it, and tell your users.
- WRP (tenox7/wrp): Apache-2.0.
- Chromium, ImageMagick, .NET: installed from their own packages under their own licences.
- Files in this repo: MIT (`LICENSE`).

## Testing

Offline, no Pi needed: `python3 -I scripts/check.py` lints `install.sh` (syntax, pins, notice, uninstall), the WebOne config (section and key names, regexes, converter whitelist) and the unit and page placeholders.

On the Pi, `test/smoke.sh` curls http://example.com and https://example.org through the proxy and expects 200. It has NOT been run (written on a Mac, nothing installed).
