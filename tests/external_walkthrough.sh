#!/bin/sh
set -eu

bootstrap=${1:?usage: external_walkthrough.sh PATH_TO_BOOTSTRAP}
case "$bootstrap" in
  /*) ;;
  *) bootstrap="$(cd "$(dirname "$bootstrap")" && pwd)/$(basename "$bootstrap")" ;;
esac

client_dir=$(mktemp -d)
trap 'rm -rf "$client_dir"' EXIT HUP INT TERM

cat >"$client_dir/prelude.fw" <<'EOF'
(module
  (type Bool * (forall (C *) (-> C (-> C C))))
  (def identity
    (forall (A *) (-> A A))
    (tlam (A *) (lam (x A) x)))
  (def choose-true Bool
    (tlam (C *) (lam (yes C) (lam (no C) yes))))
)
EOF

cat >"$client_dir/client.fw" <<'EOF'
(module
  (import "./prelude.fw")
  (main (app (tapp identity Bool) choose-true))
)
EOF

"$bootstrap" --json --check \
  --source-bytes 4096 --module-visits 8 \
  --checker-fuel 5000000 --normalization-fuel 5000000 \
  "$client_dir/client.fw" >"$client_dir/check.json"

"$bootstrap" --json --weak-head --fuel 1000 \
  --source-bytes 4096 --module-visits 8 \
  --checker-fuel 5000000 --normalization-fuel 5000000 \
  "$client_dir/client.fw" >"$client_dir/run.json"

python3 - "$client_dir/check.json" "$client_dir/run.json" <<'PY'
import json
import sys

check = json.load(open(sys.argv[1], encoding="utf-8"))
run = json.load(open(sys.argv[2], encoding="utf-8"))
assert check["status"] == "ok" and check["mode"] == "check"
assert check["resources"]["module_visits"] == 2
assert "forall C:*" in check["type"]
assert run["status"] == "ok" and run["mode"] == "run"
assert run["resources"]["module_visits"] == 2
assert run["result"]
PY

echo 'External-directory module walkthrough passed.'
