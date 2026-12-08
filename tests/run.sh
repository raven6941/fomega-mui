#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

"$root/bootstrap" "$root/examples/identity.fw" >"$tmp/identity.out"
grep -Fq ': ((forall X:*. X) -> (forall X:*. X))' "$tmp/identity.out"
grep -Fq '=> (lambda (x : (forall X:*. X)) x)' "$tmp/identity.out"

"$root/bootstrap" "$root/examples/typecase.fw" >"$tmp/typecase.out"
grep -Fq ': ((forall X:*. X) -> (forall X:*. X))' "$tmp/typecase.out"

"$root/bootstrap" --check "$root/examples/fixpoint.fw" >"$tmp/fixpoint.out"
grep -Fq ': (forall X:*. X)' "$tmp/fixpoint.out"
if grep -Fq '=>' "$tmp/fixpoint.out"; then
  echo 'fixpoint --check unexpectedly evaluated the program' >&2
  exit 1
fi

echo 'All example checks passed.'
