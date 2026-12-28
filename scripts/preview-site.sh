#!/bin/sh
# Serves the docs folder (the website) at http://127.0.0.1:${PORT:-8080}/ for a look before publishing.
# The 3D hand and head scenes are copied into docs/assets/3d the way the site workflow does (the copies are not committed).
set -eu
root="$(cd "$(dirname "$0")/.." && pwd)"
for f in three.min.js GLTFLoader.js CCDIKSolver.js capture-default.js scene3d.js hand.glb; do
  cp "$root/Sources/Ensemble/Resources/web/tour/$f" "$root/docs/assets/3d/$f"
done
cd "$root/docs"
exec python3 -m http.server "${PORT:-8080}" --bind 127.0.0.1
