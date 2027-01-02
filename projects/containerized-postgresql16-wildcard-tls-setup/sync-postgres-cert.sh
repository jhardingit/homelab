#!/usr/bin/env bash
set -euo pipefail

SRC_CRT="<CADDY_VOLUME_CERT_PATH>"
SRC_KEY="<CADDY_VOLUME_KEY_PATH>"
DEST_DIR="/home/<PI_USERNAME>/postgres/certs"
DEST_CRT="${DEST_DIR}/server.crt"
DEST_KEY="${DEST_DIR}/server.key"

# Exit quietly if cert hasn't changed
if [[ -f "$DEST_CRT" ]] && cmp -s "$SRC_CRT" "$DEST_CRT"; then
  exit 0
fi

cp "$SRC_CRT" "$DEST_CRT"
cp "$SRC_KEY" "$DEST_KEY"
chown 70:70 "$DEST_CRT" "$DEST_KEY"
chmod 644 "$DEST_CRT"
chmod 600 "$DEST_KEY"

# Reload PostgreSQL SSL config without dropping active connections
docker exec postgres psql -U <DB_USER> -d <DB_NAME> -c "SELECT pg_reload_conf();" >/dev/null
