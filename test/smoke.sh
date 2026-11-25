#!/bin/sh
# Run ON THE PI after install.sh. Usage: sh test/smoke.sh [proxy-host:port]  (default 127.0.0.1:8080)
# Checks plain http and an https site through the proxy; passes when both return 200.
PROXY=${1:-127.0.0.1:8080}
fail=0
for url in http://example.com/ https://example.org/; do
  code=$(curl -s -o /dev/null -m 30 -w '%{http_code}' -x "http://$PROXY" "$url")
  if [ "$code" = 200 ]; then echo "[OK] $url $code"; else echo "[ERROR] $url $code"; fail=1; fi
done
exit $fail
