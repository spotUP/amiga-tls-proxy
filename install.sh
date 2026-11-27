#!/bin/sh
# amiga-tls-proxy installer for Raspberry Pi OS / Debian 12 or 13 arm64 (Pi 4). Run as root. Safe to rerun.
# Usage: sh install.sh [--render] [--port N] [--render-port N] [--front-port N] [--yes] [--uninstall]
set -eu

WEBONE_VER=0.19.0
WEBONE_URL="https://github.com/atauenis/webone/releases/download/v${WEBONE_VER}/webone.${WEBONE_VER}.linux-arm64.deb"
# WebOne publishes no checksum file: this hash is of the pinned asset, computed when pinned.
WEBONE_SHA256=0207e13a0e223726bfd3f166352c74d4dff896b34df5618ec29dfa6284df3dca
WRP_VER=4.14.1
WRP_BASE="https://github.com/tenox7/wrp/releases/download/${WRP_VER}"
WRP_DEB="wrp_${WRP_VER}_linux_arm64.deb"
# Hash from the upstream checksums.txt of 4.14.1; the installer also checks it against the live file.
WRP_SHA256=166b210a301e99feec1b1ef7a393abd749e1f3cfe7ef7e5a7f4bba617149ee9c

PORT=8080
RENDER=0
RENDER_PORT=8081
FRONT_PORT=8082
YES=0
UNINSTALL=0
LIB=/usr/local/lib/amiga-tls-proxy
SHARE=/usr/share/amiga-tls-proxy
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)

while [ $# -gt 0 ]; do
  case "$1" in
    --render) RENDER=1 ;;
    --port) PORT=$2; shift ;;
    --render-port) RENDER_PORT=$2; shift ;;
    --front-port) FRONT_PORT=$2; shift ;;
    --yes) YES=1 ;;
    --uninstall) UNINSTALL=1 ;;
    *) echo "unknown flag: $1" >&2; exit 2 ;;
  esac
  shift
done

die() { echo "[ERROR] $*" >&2; exit 1; }
say() { echo "[OK] $*"; }
sha_ok() { echo "$2  $1" | sha256sum -c - >/dev/null 2>&1; }

[ "$(id -u)" -eq 0 ] || die "run as root (sudo sh install.sh)"

if [ "$UNINSTALL" -eq 1 ]; then
  systemctl disable --now webone wrp amiga-tls-front 2>/dev/null || true
  rm -f /etc/webone.conf.d/50-amiga.conf /etc/systemd/system/wrp.service \
        /etc/systemd/system/amiga-tls-front.service \
        /etc/systemd/system/webone.service.d/50-amiga.conf
  rm -rf "$LIB" "$SHARE"
  systemctl daemon-reload
  apt-get remove -y webone wrp 2>/dev/null || true
  userdel amiga-tls-proxy 2>/dev/null || true
  say "removed (imagemagick, chromium, dotnet left installed; profile dir /var/lib/amiga-tls-proxy kept)"
  exit 0
fi

[ "$(uname -m)" = aarch64 ] || die "arm64 only (got $(uname -m))"
# shellcheck disable=SC1091
. /etc/os-release
case "${ID:-}:${VERSION_ID:-}" in
  debian:12|debian:13|raspbian:12|raspbian:13) ;;
  *) die "Debian 12/13 or Raspberry Pi OS only (got ${ID:-?} ${VERSION_ID:-?})" ;;
esac

APT="apt-get install -y"
[ "$YES" -eq 1 ] || APT="apt-get install"
export DEBIAN_FRONTEND=noninteractive
apt-get update -y
$APT --no-install-recommends curl ca-certificates imagemagick coreutils python3

# WebOne needs the .NET runtime; Debian has none in main, the Microsoft repo may be needed.
if ! command -v dotnet >/dev/null 2>&1; then
  # Debian has no dotnet package; fall back to Microsoft's installer script (runtime only).
  { $APT --no-install-recommends dotnet-runtime-10.0 ||
    { curl -fsSL https://dot.net/v1/dotnet-install.sh -o /tmp/dotnet-install.sh &&
      bash /tmp/dotnet-install.sh --runtime dotnet --channel 10.0 --install-dir /usr/share/dotnet &&
      ln -sf /usr/share/dotnet/dotnet /usr/bin/dotnet; }; } ||
    die ".NET 10 runtime install failed (see https://learn.microsoft.com/dotnet/core/install/linux-debian)."
fi

TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT

if ! dpkg -s webone 2>/dev/null | grep -q "^Version: ${WEBONE_VER}"; then
  curl -fL -o "$TMP/webone.deb" "$WEBONE_URL"
  sha_ok "$TMP/webone.deb" "$WEBONE_SHA256" || die "WebOne checksum mismatch"
  apt-get install -y --no-install-recommends "$TMP/webone.deb"
fi
say "WebOne ${WEBONE_VER}"

mkdir -p /etc/webone.conf.d /etc/systemd/system/webone.service.d "$LIB" "$SHARE/www"
sed "s/^Port=.*/Port=${PORT}/" "$HERE/config/50-amiga.conf" > /etc/webone.conf.d/50-amiga.conf
install -m 755 "$HERE/config/amiga-gifconv" "$LIB/amiga-gifconv"
install -m 644 "$HERE/systemd/webone-amiga.conf" /etc/systemd/system/webone.service.d/50-amiga.conf

if [ "$RENDER" -eq 1 ]; then
  $APT --no-install-recommends chromium
  if ! dpkg -s wrp 2>/dev/null | grep -q "^Version: ${WRP_VER}"; then
    curl -fL -o "$TMP/$WRP_DEB" "$WRP_BASE/$WRP_DEB"
    curl -fL -o "$TMP/checksums.txt" "$WRP_BASE/checksums.txt"
    sha_ok "$TMP/$WRP_DEB" "$WRP_SHA256" || die "WRP checksum mismatch (pinned)"
    (cd "$TMP" && grep " $WRP_DEB\$" checksums.txt | sha256sum -c - >/dev/null) || die "WRP checksum mismatch (upstream file)"
    apt-get install -y "$TMP/$WRP_DEB"
  fi
  WRP_BIN=$(command -v wrp) || die "wrp binary not found after install"
  id amiga-tls-proxy >/dev/null 2>&1 ||
    useradd --system --home /var/lib/amiga-tls-proxy --create-home --shell /usr/sbin/nologin amiga-tls-proxy
  sed "s|@WRP_BIN@|${WRP_BIN}|;s|@RENDER_PORT@|${RENDER_PORT}|" "$HERE/systemd/wrp.service" > /etc/systemd/system/wrp.service
fi

# Front door: static page plus /health, served by python's http.server.
HOST=$(hostname -I | awk '{print $1}')
RLINE=""
[ "$RENDER" -eq 1 ] && RLINE="<li>Tier 2, render: proxy @HOST@:${RENDER_PORT} for pages tier 1 cannot show (slower, picture of the page).</li>"
sed "s|@HOST@|${HOST}|g;s|@PORT@|${PORT}|g;s|@RENDER_LINE@|${RLINE}|" "$HERE/www/index.html" | sed "s|@HOST@|${HOST}|g" > "$SHARE/www/index.html"
install -m 644 "$HERE/www/health" "$SHARE/www/health"
sed "s|@FRONT_PORT@|${FRONT_PORT}|" "$HERE/systemd/amiga-tls-front.service" > /etc/systemd/system/amiga-tls-front.service

systemctl daemon-reload
systemctl enable webone amiga-tls-front
systemctl restart webone amiga-tls-front
if [ "$RENDER" -eq 1 ]; then systemctl enable wrp; systemctl restart wrp; fi

cat <<MSG

[OK] Installed. Tier 1 (rewrite): http://${HOST}:${PORT}
$( [ "$RENDER" -eq 1 ] && echo "     Tier 2 (render):  http://${HOST}:${RENDER_PORT}" )
     Front door page:   http://${HOST}:${FRONT_PORT}/   (health: /health)
Set tier 1 as the plain HTTP proxy in IBrowse, AWeb or NetSurf. See README.md.

NOTICE (WebOne license): this proxy decrypts HTTPS and downgrades it to plain
HTTP on your LAN. Everybody using it must be told that traffic is modified and
that this is a security risk. There is no allowlist: keep it on a trusted LAN,
never expose the port to the internet.
MSG
