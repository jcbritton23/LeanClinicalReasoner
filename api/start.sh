#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
umask 077
mkdir -p private
if [ ! -s private/api.token ]; then
    python3 -c 'import secrets; print(secrets.token_hex(32))' > private/api.token
fi
export LCR_TOKEN="$(cat private/api.token)"
export HF_HUB_OFFLINE=1
export TRANSFORMERS_OFFLINE=1
lake build direct
PY=python3
if [ -x .venv/bin/python ]; then
    PY=.venv/bin/python
fi
exec "$PY" api/server.py "$@"
