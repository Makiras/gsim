#!/usr/bin/env bash
# Run from the repository root on Ubuntu 22.04, on the target architecture.
set -euo pipefail
work=$PWD/build/release
version=${1:?usage: compile.sh VERSION LLVM_VERSION}
llvm=${2:?missing LLVM version}
[[ $(getconf GNU_LIBC_VERSION) == 'glibc 2.35' ]] || { echo 'Expected glibc 2.35' >&2; exit 1; }
[[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+(\.dev[0-9]+\+g[0-9a-f]+)?$ ]] || exit 1
export PATH="/usr/lib/llvm-${llvm%%.*}/bin:$PATH"
export CC=clang CXX=clang++
[[ $(clang++ -dumpversion) == "$llvm" ]] || { echo "Expected Clang $llvm" >&2; exit 1; }
prefix=$work/deps
jobs=${JOBS:-$(nproc)}
mkdir -p "$work/downloads"
fetch() {
  local file="$work/downloads/${1##*/}"
  if [[ ! -f $file ]]; then
    curl -fLsS --retry 4 "$1" -o "$file.part"
    mv "$file.part" "$file"
  fi
  echo "$2  $file" | sha256sum -c -
}

gmp_options=(--enable-static --disable-shared)
jemalloc_options=(--enable-static --disable-shared)
guard=
case $(uname -m) in
  x86_64)
    suffix=X64
    march=x86-64-v3
    gmp_march=x86-64
    gmp_options+=(--enable-fat)
    guard=$work/check-cpu.o
    ;;
  aarch64)
    suffix=ARM64
    march=armv8-a
    gmp_march=armv8-a
    # Avoid tuning GMP for the runner's particular ARM core. Support 64 KiB pages.
    gmp_options+=(--build=aarch64-linux-gnu)
    jemalloc_options+=(--with-lg-page=16)
    ;;
  *) echo 'Unsupported release architecture' >&2; exit 1 ;;
esac

export LDFLAGS='-fuse-ld=lld -no-pie -Wl,--gc-sections'
common='-O3 -ffunction-sections -fdata-sections -fno-plt -fno-pie'

key="$llvm-$march-$(sha256sum scripts/release/compile.sh)"
if [[ ! -f $prefix/complete || $(cat "$prefix/complete") != "$key" ]]; then
  gmp='gmp-6.3.0'
  jemalloc='jemalloc-5.4.0'
  fetch "https://ftp.gnu.org/gnu/gmp/$gmp.tar.xz" \
    a3c2b80201b89e68616f4ad30bc66aee4927c3ce50e33929ca819d5c43538898
  fetch "https://github.com/jemalloc/jemalloc/releases/download/${jemalloc#jemalloc-}/$jemalloc.tar.bz2" \
    200776fac271093e7c2f21edd6d62657ecd2be578d9328633f2a86bfa6ef4f1d
  rm -rf "$prefix" "${work:?}/$gmp" "${work:?}/$jemalloc"
  mkdir -p "$prefix/licenses"
  (
    cd "$work"
    tar xf "downloads/$gmp.tar.xz"
    cd "$gmp"
    CFLAGS="$common -march=$gmp_march" ./configure --prefix="$prefix" "${gmp_options[@]}"
    make -j"$jobs"
    make install
    cp COPYING.LESSERv3 COPYINGv3 "$prefix/licenses/"
  )
  (
    cd "$work"
    tar xf "downloads/$jemalloc.tar.bz2"
    cd "$jemalloc"
    CFLAGS="$common -march=$march" CXXFLAGS="$common -march=$march" \
      ./configure --prefix="$prefix" "${jemalloc_options[@]}"
    make -j"$jobs" install_include install_lib_static
    cp COPYING "$prefix/licenses/jemalloc-COPYING"
  )
  echo "$key" > "$prefix/complete"
fi

if [[ -n $guard ]]; then
  clang -O2 -march=x86-64 -mxsave -fno-pie -c scripts/release/x86-64-v3.c -o "$guard"
fi
# Feed flags through the environment so the Makefile still appends its own
# includes, defines and -pthread. The prefix contains only static archives.
export CXXFLAGS="$common -march=$march -flto -I$prefix/include"
export LDFLAGS="$LDFLAGS -L$prefix/lib $guard -Wl,-s,-Map,$work/gsim.map"
# The Makefile doesn't track changes to GSIM_VERSION or the release flags.
rm -rf "$work/gsim" "$work/dist"
make -j"$jobs" build-gsim BUILD_DIR="$work" GSIM_VERSION="$version" MALLOC=jemalloc STATIC=0
for archive in libgmp.a libjemalloc.a; do
  grep -Fq "$prefix/lib/${archive}(" "$work/gsim.map"
done
mkdir -p "$work/dist"
cp "$work/gsim/gsim" "$work/dist/gsim-clang$llvm-$suffix"
