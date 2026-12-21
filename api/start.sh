#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
umask 077
mkdir -p private
if [ ! -s private/api.token ]; then
    python3 -c 'import secrets; print(secrets.token_hex(32))' > private/api.token
fi
export LCR_TOKEN="$(cat private/api.token)"
lake build direct
exec python3 api/server.py "$@"
