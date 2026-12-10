#!/bin/bash
# Swap the running qcom-iris module.
#   sudo ./swap-iris.sh patched   # load out-<pkgrel>/qcom-iris.ko (next to this script, or $IRIS_KO) until reboot or "stock"
#   sudo ./swap-iris.sh stock     # back to the packaged module
# Nothing is installed; a reboot always brings the stock module back.
set -euo pipefail
[[ $EUID -eq 0 ]] || { echo "run with sudo" >&2; exit 1; }
krel=$(uname -r)
rel=$(sed -E 's/^[0-9.]+-([0-9]+)-.*/\1/' <<<"$krel")
ko=${IRIS_KO:-$(cd "$(dirname "$0")" && pwd)/out-$rel/qcom-iris.ko}

if fuser /dev/video0 /dev/video1 >/dev/null 2>&1; then
  echo "the Iris decoder/encoder is in use:"; fuser -v /dev/video0 /dev/video1; exit 1
fi
echo "iris-swap-$1" >/dev/kmsg
case ${1:-} in
  patched)
    [[ $(modinfo -F vermagic "$ko" | cut -d' ' -f1) == "$krel" ]] || { echo "no module for $krel" >&2; exit 1; }
    tmp=$(mktemp -d /root/iris-swap.XXXXXX)
    install -m 0644 -o root -g root "$ko" "$tmp/qcom-iris.ko"
    rmmod qcom_iris
    insmod "$tmp/qcom-iris.ko" || { echo "insmod failed, restoring stock"; modprobe qcom_iris; rm -rf "$tmp"; exit 1; }
    rm -rf "$tmp" ;;
  stock)
    rmmod qcom_iris; modprobe qcom_iris ;;
  *) echo "usage: $0 patched|stock" >&2; exit 2 ;;
esac
sleep 2
echo "loaded srcversion $(cat /sys/module/qcom_iris/srcversion) (stock is $(modinfo -F srcversion qcom_iris))"
