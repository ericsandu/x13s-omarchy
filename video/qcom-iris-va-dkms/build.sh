#!/bin/bash
# DKMS build for qcom-iris with the VA-API patches (X13s, HFI gen1 firmware).
#
# bases/<name>/ holds the unpatched iris source of one linux-omarchy build
# (vanilla stable + Omarchy's own iris patches). A base is used only if its
# unpatched build is code-identical to the kernel's stock qcom-iris module;
# then patches/ go on top. No matching base: fail, and DKMS leaves the stock
# module alone. Add a base for a new kernel with prepare-iris-src.sh.
set -euo pipefail
kver=${1:?kernel version}
here=$(cd "$(dirname "$0")" && pwd)
kdir=/usr/lib/modules/$kver
stock=$(find "$kdir/kernel/drivers/media/platform/qcom/iris" -name 'qcom-iris.ko*' 2>/dev/null | head -1)
# Once DKMS has installed its own build for this kernel, the stock module lives in original_module/.
[[ -n $stock ]] || stock=$(find "/var/lib/dkms/qcom-iris-va/original_module/$kver" -name 'qcom-iris.ko*' \
  ! -name '*.origin' 2>/dev/null | head -1)
[[ -n $stock ]] || { echo "no stock qcom-iris in $kver" >&2; exit 1; }

disasm() { objdump -d "$1" | sed 's/^ *[0-9a-f]*://; s/<[^>]*>//g' | grep -v 'file format' | md5sum | cut -d' ' -f1; }
build() { make -C "$kdir/build" M="$1" CONFIG_VIDEO_QCOM_IRIS=m modules -j"$(nproc)" >/dev/null; }

case $stock in
  *.zst) zstd -qdc "$stock" >"$here/stock.ko" ;;
  *.xz) xz -dc "$stock" >"$here/stock.ko" ;;
  *.gz) gzip -dc "$stock" >"$here/stock.ko" ;;
  *) cp "$stock" "$here/stock.ko" ;;
esac
want=$(disasm "$here/stock.ko")
echo "stock $stock: $want"

match=""
for base in "$here"/bases/*/; do
  name=$(basename "$base")
  rm -rf "$here/try"; cp -r "$base" "$here/try"
  if build "$here/try" 2>/dev/null && [[ $(disasm "$here/try/qcom-iris.ko") == "$want" ]]; then
    match=$name; echo "base $name matches"; break
  fi
  echo "base $name does not match"
done
rm -rf "$here/try"
[[ -n $match ]] || { echo "no base matches the stock module of $kver; keeping stock qcom-iris" >&2; exit 1; }

rm -rf "$here/out"; cp -r "$here/bases/$match" "$here/out"
for p in "$here"/patches/*.patch; do
  patch -d "$here/out" -p6 --fuzz=0 --no-backup-if-mismatch -s <"$p"
  echo "applied $(basename "$p")"
done
build "$here/out"
echo "built $here/out/qcom-iris.ko from base $match"
