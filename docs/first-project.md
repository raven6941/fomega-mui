# First project outside the repository

Fωμi is built with OCaml 5.4.1, the compiler version pinned in
[`ci.yml`](../.github/workflows/ci.yml). There are no third-party OCaml
libraries to install; the build uses the standard library and `unix.cma`.

## Install the pinned compiler and run the suite

With opam initialized, clone the repository and create a local switch:

```sh
git clone https://github.com/raven6941/fomega-mui.git
cd fomega-mui
opam switch create . 5.4.1
eval "$(opam env --switch=. --set-switch)"
make test
```

`make test` builds the bootstrap and runs the calculus, binding, quotation,
elaboration, CLI, and module tests. One CLI test creates a temporary project
outside the checkout, imports a sibling library by a relative path, checks it,
and runs it with explicit compile-time and runtime budgets.

## Create a client module in another directory

Build the bootstrap from the repository root, then create two files in a
separate directory. The library exports a Church Boolean type, a polymorphic
identity function, and a true value:

```sh
make
client_dir="$(mktemp -d)"
cat > "$client_dir/prelude.fw" <<'EOF'
(module
  (type Bool * (forall (C *) (-> C (-> C C))))
  (def identity
    (forall (A *) (-> A A))
    (tlam (A *) (lam (x A) x)))
  (def choose-true Bool
    (tlam (C *) (lam (yes C) (lam (no C) yes))))
)
EOF
cat > "$client_dir/client.fw" <<'EOF'
(module
  (import "./prelude.fw")
  (main (app (tapp identity Bool) choose-true))
)
EOF
```

Check and run it using the bootstrap in the checkout. The limits are shared
across the import and client module; evaluation uses its own budget:

```sh
./bootstrap --json --check \
  --source-bytes 4096 --module-visits 8 \
  --checker-fuel 5000000 --normalization-fuel 5000000 \
  "$client_dir/client.fw"

./bootstrap --json --weak-head --fuel 1000 \
  --source-bytes 4096 --module-visits 8 \
  --checker-fuel 5000000 --normalization-fuel 5000000 \
  "$client_dir/client.fw"
```

The check record reports a Church Boolean type and two module visits. The run
record also includes the evaluated Church `true` result. `--json` writes a
single machine-readable success record to stdout; stable resource-limit errors
go to stderr with a nonzero exit status. Remove the temporary project when it
is no longer needed with `rm -r "$client_dir"`.

For a short regression of this workflow, run:

```sh
sh tests/external_walkthrough.sh ./bootstrap
```
