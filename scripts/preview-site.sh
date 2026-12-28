#!/bin/sh
# Serves the docs folder (the website) at http://127.0.0.1:${PORT:-8080}/ for a look before publishing.
set -eu
cd "$(dirname "$0")/../docs"
exec python3 -m http.server "${PORT:-8080}" --bind 127.0.0.1
