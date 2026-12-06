#!/usr/bin/env bash
# Usage: smoke-test.sh <base-url>
# Passes once the storefront and the catalog behind it answer through the public URL.
set -euo pipefail

url="${1:?base URL required}"

check() {
  curl -fsS -o /dev/null --max-time 10 \
    --retry 20 --retry-delay 15 --retry-all-errors \
    -w "%{http_code} ${url}$1\n" "${url}$1"
}

check /            # ui home page (DNS, TLS, ALB, ui task)
check /catalog     # ui -> catalog -> MySQL (Service Connect, RDS)
