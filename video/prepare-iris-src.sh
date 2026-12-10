#!/bin/bash
# Build the qcom-iris module source for one linux-omarchy kernel, with the
# qcom-va-driver kernel patches on top.
#
#   prepare-iris-src.sh <kernel-release> <omarchy-pkgs-commit> <outdir>
#   e.g. prepare-iris-src.sh 7.3.6-47-omarchy ffcda51f70 ./out-47
#
# Steps:
#  1. vanilla stable v<kver> drivers/media/platform/qcom/iris
#  2. + Omarchy's iris patches from omacom/omarchy-pkgs at <commit>
#  3. build it and compare the disassembly with the installed stock module;
#     stop if they differ (the source would not match the running kernel)
#  4. + qcom-va-driver patches/ (decode order, 64 capture buffers, deblocking,
#     error timestamps, NOSHOW recycling)
#  5. build again; outdir/src holds the patched source, outdir/qcom-iris.ko the module
set -euo pipefail

krel=${1:?kernel release, e.g. 7.3.6-47-omarchy}
commit=${2:?omarchy-pkgs commit for that pkgrel}
out=$(realpath -m "${3:?outdir}")
here=$(cd "$(dirname "$0")" && pwd)
kver=${krel%%-*}
kdir=/usr/lib/modules/$krel
stock=$kdir/kernel/drivers/media/platform/qcom/iris/qcom-iris.ko.zst
vapatches=$here/va-patches
work=$(mktemp -d "${TMPDIR:-/tmp}/iris-src.XXXXXX")
trap 'rm -rf "$work"' EXIT

[[ -f $kdir/build/Makefile ]] || { echo "no headers for $krel" >&2; exit 1; }
# DKMS moves the stock module to original_module/ once its own build is installed.
[[ -f $stock ]] || stock=/var/lib/dkms/qcom-iris-va/original_module/$krel/$(uname -m)/qcom-iris.ko.zst
[[ -f $stock ]] || { echo "no stock module for $krel" >&2; exit 1; }

echo ">> vanilla v$kver"
git clone -q --depth 1 --filter=blob:none --sparse -b "v$kver" \
  https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git "$work/k" 2>/dev/null
git -C "$work/k" sparse-checkout set drivers/media/platform/qcom/iris

echo ">> omarchy-pkgs $commit"
sha=$(gh api "repos/omacom/omarchy-pkgs/commits/$commit" --jq .sha)
git clone -q --depth 1 --filter=blob:none --no-checkout https://github.com/omacom/omarchy-pkgs "$work/o"
git -C "$work/o" fetch -q --depth 1 --filter=blob:none origin "$sha"
git -C "$work/o" sparse-checkout set pkgbuilds/linux-omarchy-aarch64
git -C "$work/o" checkout -q "$sha"
P=$work/o/pkgbuilds/linux-omarchy-aarch64
echo "   PKGBUILD pkgrel=$(sed -n 's/^pkgrel=//p' "$P/PKGBUILD")"
# Only the patches the PKGBUILD actually lists, in its order.
mapfile -t listed < <(sed -n '/^source=(/,/^)/p' "$P/PKGBUILD" | grep -oE '[0-9A-Za-z._+-]+\.patch' || true)
[[ ${#listed[@]} -gt 0 ]] || mapfile -t listed < <(cd "$P" && ls *.patch)
for p in "${listed[@]}"; do
  [[ -f $P/$p ]] || continue
  # Path prefixes vary (a/ b/, 1a/ 2b/); git apply -p1 strips any of them.
  grep -qE '^\+\+\+ [^/ ]+/drivers/media/platform/qcom/iris/' "$P/$p" || continue
  git -C "$work/k" apply --include='drivers/media/platform/qcom/iris/*' "$P/$p"
  echo "   + $p"
done

build() {  # $1 = source dir
  make -s -C "$kdir/build" M="$1" CONFIG_VIDEO_QCOM_IRIS=m modules -j"$(nproc)" >/dev/null
}
disasm() { objdump -d "$1" | sed 's/^ *[0-9a-f]*://; s/<[^>]*>//g' | grep -v 'file format' | md5sum | cut -d' ' -f1; }

echo ">> verify against the stock module"
cp -r "$work/k/drivers/media/platform/qcom/iris" "$work/verify"
build "$work/verify"
zstd -qdc "$stock" >"$work/stock.ko"
a=$(disasm "$work/stock.ko"); b=$(disasm "$work/verify/qcom-iris.ko")
if [[ $a != "$b" ]]; then
  echo "!! rebuilt module differs from $stock: wrong omarchy-pkgs commit?" >&2
  exit 2
fi
echo "   identical code ($a)"

rm -rf "$out"; mkdir -p "$out"
cp -r "$work/k/drivers/media/platform/qcom/iris" "$out/base"
echo ">> va patches"
for p in "$vapatches"/*.patch; do
  git -C "$work/k" apply "$p"
  echo "   + $(basename "$p")"
done
cp -r "$work/k/drivers/media/platform/qcom/iris" "$out/src"
build "$out/src"
cp "$out/src/qcom-iris.ko" "$out/qcom-iris.ko"
make -s -C "$kdir/build" M="$out/src" clean >/dev/null
echo "$krel $sha" >"$out/BASE"
echo ">> done: $out/qcom-iris.ko (vermagic $(modinfo -F vermagic "$out/qcom-iris.ko"))"
