# amiga-tls-proxy

Installer, config and Amiga tuning that package two existing proxies on a Raspberry Pi (OS 64-bit, Debian 12, arm64) so old Amiga browsers can reach modern https sites. No proxy code of our own.

- Tier 1, rewrite (WebOne 0.19.0, port 8080): fetches https, serves plain http, rewrites https links to http, converts images to GIF at max 640 px wide and 256 colours.
- Tier 2, render (WRP 4.14.1, port 8081, optional `--render`): headless Chromium renders the page to a 640x480 16-colour GIF with an image map; clicks and form text go back to the Pi. Use it for pages tier 1 cannot show.

## Install (on the Pi, as root)

    sh install.sh [--render] [--port 8080] [--render-port 8081] [--yes]
    sh install.sh --uninstall

Rerun is safe. The WebOne arm64 .deb is pinned to v0.19.0 (asset `webone.0.19.0.linux-arm64.deb`); WRP to 4.14.1 (checksum verified from its `checksums.txt`; WebOne publishes none, so its download is not checksum-verified). WebOne needs the .NET 10 runtime; if `apt` cannot find it, add the Microsoft apt repo and rerun.

Config: `config/50-amiga.conf` goes to `/etc/webone.conf.d/` and survives WebOne upgrades. Each tweak is commented there.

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

`test/smoke.sh` curls http://example.com and https://example.org through the proxy and expects 200. It has to run on the Pi after install; it has NOT been run (written on a Mac, nothing installed).
