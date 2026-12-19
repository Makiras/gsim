#!/usr/bin/env bash
set -euo pipefail
root=$PWD
version=${1:?usage: smoke.sh VERSION}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
native=("$root"/build/release/dist/gsim-clang*)
test "${#native[@]}" = 1
gsim=${native[0]}
if [[ ${2:-} == --wheel ]]; then
  python3 -m venv "$tmp/env"
  "$tmp/env/bin/python" -m pip install --no-index --no-deps build/release/dist/*.whl
  cmp "$gsim" "$tmp/env/bin/gsim"
  gsim=$tmp/env/bin/gsim
fi

# Exercise the installed tool away from the source tree, including the parser
# threads and the FST header normally embedded by Clang at compile time.
cd "$tmp"
"$gsim" --version | grep -F "GSIM: $version  Allocator:jemalloc"
"$gsim" --help >/dev/null
if "$gsim" --threads=0 >invalid.log 2>&1; then exit 1; fi
grep -F 'expects a positive number' invalid.log
"$gsim" --threads=2 --parse-only "$root/test/signed-head.fir" >/dev/null
"$gsim" --trace-fst --dir out "$root/test/fst-custom-timestamp.fir" >/dev/null
cmp "$root/include/gsimFst.h" out/gsimFst.h
test -s out/gsim_fst_impl.cpp

if [[ $(uname -m) == x86_64 ]]; then
  status=0
  qemu-x86_64 -cpu Nehalem "$gsim" --version 2>cpu.log || status=$?
  test "$status" = 1
  grep -F 'requires x86-64-v3' cpu.log
fi
