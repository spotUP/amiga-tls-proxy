#!/bin/sh
# amiga-tls-proxy installer for Raspberry Pi OS / Debian 12 arm64. Run as root. Safe to rerun.
# Usage: sh install.sh [--render] [--port N] [--render-port N] [--yes] [--uninstall]
set -eu

WEBONE_VER=0.19.0
WEBONE_URL="https://github.com/atauenis/webone/releases/download/v${WEBONE_VER}/webone.${WEBONE_VER}.linux-arm64.deb"
WRP_VER=4.14.1
WRP_BASE="https://github.com/tenox7/wrp/releases/download/${WRP_VER}"
WRP_DEB="wrp_${WRP_VER}_linux_arm64.deb"

PORT=8080
RENDER=0
RENDER_PORT=8081
YES=0
UNINSTALL=0
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)

while [ $# -gt 0 ]; do
  case "$1" in
    --render) RENDER=1 ;;
    --port) PORT=$2; shift ;;
    --render-port) RENDER_PORT=$2; shift ;;
    --yes) YES=1 ;;
    --uninstall) UNINSTALL=1 ;;
    *) echo "unknown flag: $1" >&2; exit 2 ;;
  esac
  shift
done

die() { echo "[ERROR] $*" >&2; exit 1; }
say() { echo "[OK] $*"; }

[ "$(id -u)" -eq 0 ] || die "run as root (sudo sh install.sh)"

if [ "$UNINSTALL" -eq 1 ]; then
  systemctl disable --now webone wrp 2>/dev/null || true
  rm -f /etc/webone.conf.d/50-amiga.conf /etc/systemd/system/wrp.service \
        /etc/systemd/system/webone.service.d/50-amiga.conf
  systemctl daemon-reload
  apt-get remove -y webone wrp 2>/dev/null || true
  say "removed (data in /var/lib/amiga-tls-proxy kept)"
  exit 0
fi

[ "$(uname -m)" = aarch64 ] || die "arm64 only (got $(uname -m))"
grep -q '^ID=\(debian\|raspbian\)' /etc/os-release || die "Debian or Raspberry Pi OS only"

APT="apt-get install -y"
[ "$YES" -eq 1 ] || APT="apt-get install"
export DEBIAN_FRONTEND=noninteractive
apt-get update -y
$APT --no-install-recommends curl ca-certificates imagemagick

# WebOne needs the .NET runtime; Debian 12 has none in main, Microsoft repo may be needed.
if ! command -v dotnet >/dev/null 2>&1; then
  $APT --no-install-recommends dotnet-runtime-10.0 ||
    die ".NET 10 runtime missing. Add the Microsoft apt repo (https://learn.microsoft.com/dotnet/core/install/linux-debian), then rerun."
fi

TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT

if ! dpkg -s webone 2>/dev/null | grep -q "^Version: ${WEBONE_VER}"; then
  curl -fL -o "$TMP/webone.deb" "$WEBONE_URL"
  # shellcheck disable=SC2086
  apt-get install -y --no-install-recommends "$TMP/webone.deb"
fi
say "WebOne ${WEBONE_VER}"

mkdir -p /etc/webone.conf.d /etc/systemd/system/webone.service.d
sed "s/^Port=.*/Port=${PORT}/" "$HERE/config/50-amiga.conf" > /etc/webone.conf.d/50-amiga.conf
cat > /etc/systemd/system/webone.service.d/50-amiga.conf <<UNIT
[Service]
MemoryMax=512M
Nice=5
Restart=on-failure
UNIT

if [ "$RENDER" -eq 1 ]; then
  $APT --no-install-recommends chromium
  if ! dpkg -s wrp 2>/dev/null | grep -q "^Version: ${WRP_VER}"; then
    curl -fL -o "$TMP/$WRP_DEB" "$WRP_BASE/$WRP_DEB"
    curl -fL -o "$TMP/checksums.txt" "$WRP_BASE/checksums.txt"
    (cd "$TMP" && grep " $WRP_DEB\$" checksums.txt | sha256sum -c -) || die "WRP checksum mismatch"
    apt-get install -y "$TMP/$WRP_DEB"
  fi
  WRP_BIN=$(command -v wrp) || die "wrp binary not found after install"
  id amiga-tls-proxy >/dev/null 2>&1 ||
    useradd --system --home /var/lib/amiga-tls-proxy --create-home --shell /usr/sbin/nologin amiga-tls-proxy
  # 640x480x16 palette GIF suits AGA/OCS screens; ismap = click map mode.
  cat > /etc/systemd/system/wrp.service <<UNIT
[Unit]
Description=WRP remote render proxy (amiga-tls-proxy tier 2)
After=network-online.target
Wants=network-online.target

[Service]
User=amiga-tls-proxy
ExecStart=${WRP_BIN} -l :${RENDER_PORT} -m ismap -t gif -g 640x480x16 -d -h -b /usr/bin/chromium
Restart=on-failure
MemoryMax=1G
Nice=5
ProtectSystem=strict
ProtectHome=true
PrivateTmp=true
ReadWritePaths=/var/lib/amiga-tls-proxy

[Install]
WantedBy=multi-user.target
UNIT
fi

systemctl daemon-reload
systemctl enable webone
systemctl restart webone
if [ "$RENDER" -eq 1 ]; then systemctl enable wrp; systemctl restart wrp; fi

cat <<MSG

[OK] Installed. Tier 1 (rewrite): http://<pi-ip>:${PORT}
$( [ "$RENDER" -eq 1 ] && echo "     Tier 2 (render):  http://<pi-ip>:${RENDER_PORT}" )
Set this as the plain HTTP proxy in IBrowse, AWeb or NetSurf. See README.md.

NOTICE (WebOne license): this proxy decrypts HTTPS and downgrades it to plain
HTTP on your LAN. Everybody using it must be told that traffic is modified and
that this is a security risk. There is no allowlist: keep it on a trusted LAN,
never expose the port to the internet.
MSG
