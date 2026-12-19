#!/usr/bin/env bash
# Build the release CLI against Jammy's system runtimes and two private archives.
set -euo pipefail
prefix=$PWD/build/deps
jobs=$(nproc)
export CC=clang CXX=clang++
export LDFLAGS='-fuse-ld=lld -no-pie -Wl,--gc-sections'
flags='-O3 -ffunction-sections -fdata-sections -fno-pie -fno-plt'
case $(uname -m) in
  x86_64)  arch=x86-64-v3; gmp=(--enable-fat); jemalloc=() ;;
  aarch64) arch=armv8-a; gmp=(--build=aarch64-linux-gnu); jemalloc=(--with-lg-page=16) ;;
  *) exit 1 ;;
esac

build_dep() (
  local url=$1 sha=$2 options=$3
  shift 3
  tmp=$(mktemp -d)
  trap 'rm -rf "$tmp"' EXIT
  cd "$tmp"
  curl -fsSL --retry 4 "$url" -o archive
  echo "$sha  archive" | sha256sum -c -
  tar xf archive --strip-components=1
  CFLAGS="$options" CXXFLAGS="$options" ./configure --prefix="$prefix" --disable-shared --enable-static "$@"
  make -j"$jobs" install
  mkdir -p "$prefix/licenses"
  if [[ -f COPYING.LESSERv3 ]]; then
    cp COPYING.LESSERv3 COPYINGv3 "$prefix/licenses/"
  else
    cp COPYING "$prefix/licenses/jemalloc-COPYING"
  fi
)

if [[ ! -f $prefix/lib/libgmp.a || ! -f $prefix/lib/libjemalloc.a ]]; then
  # GMP runs compiler probes without LDFLAGS. Keep -fno-pie out of its probes
  # and let the fat library select its own assembly implementations on x86.
  build_dep https://ftp.gnu.org/gnu/gmp/gmp-6.3.0.tar.xz \
    a3c2b80201b89e68616f4ad30bc66aee4927c3ce50e33929ca819d5c43538898 -O3 "${gmp[@]}"
  build_dep https://github.com/jemalloc/jemalloc/releases/download/5.4.0/jemalloc-5.4.0.tar.bz2 \
    200776fac271093e7c2f21edd6d62657ecd2be578d9328633f2a86bfa6ef4f1d "$flags -march=$arch" "${jemalloc[@]}"
fi

# Environment flags preserve the Makefile's own includes, defines and -pthread.
export CXXFLAGS="$flags -march=$arch -flto -I$prefix/include"
export LDFLAGS="$LDFLAGS -L$prefix/lib -Wl,-s"
make -j"$jobs" MALLOC=jemalloc GSIM_VERSION="$1" build-gsim
readelf -h build/gsim/gsim | grep -E 'Type: +EXEC'
ldd build/gsim/gsim | tee build/linked-libs
grep -F libstdc++.so build/linked-libs
if grep -E 'lib(gmp|jemalloc)\.so|not found' build/linked-libs; then exit 1; fi
