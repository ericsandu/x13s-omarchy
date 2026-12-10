# Hardware video decode (VA-API) on the X13s

Two local packages give the X13s hardware video **decode** through VA-API. Encode is switched off on purpose; see
[TODO: hardware encode](#todo-hardware-encode).

| Package | What it is |
|---|---|
| `qcom-iris-va-dkms/` | The `qcom-iris` V4L2 driver rebuilt by DKMS with the patches in `va-patches/`. The X13s video firmware speaks HFI **gen1**, and the VA driver needs decode-order output and a larger capture pool, which upstream only has for gen2 (patch 0101 ports them to gen1). |
| `qcom-va-driver/` | [radxa-pkg/qcom-va-driver](https://github.com/radxa-pkg/qcom-va-driver) pinned to one commit, built without the CDSP VPP, with `0001-decode-only-...patch`: the driver only looks for the encoder when `IRIS_VAAPI_ENCODE=1` is set. |

Tested on one 21BX with `linux-omarchy` 7.3.6-47: H.264 (with B-frames), HEVC and VP9 decode through ffmpeg give
frames bit-identical to software decode, at about 130 fps for 1080p including the copy back to the CPU. Chromium, Electron apps
and mpv (`hwdec=vaapi`) use it without extra flags.

## Install

```bash
sudo snapper -c root create -d "qcom video decode"
cd video/qcom-iris-va-dkms && makepkg -f && sudo pacman -U qcom-iris-va-dkms-*.pkg.tar.*
cd ../qcom-va-driver && makepkg -f && sudo pacman -U qcom-va-driver-*.pkg.tar.*
vainfo   # should list H.264, HEVC and VP9 decode profiles, and no encode entrypoints
```

`pacman -R qcom-iris-va-dkms qcom-va-driver` brings back the stock driver and software decoding.

## How the DKMS build stays safe

`bases/<kernel release>/` holds the unpatched iris source for one `linux-omarchy` build (vanilla stable plus Omarchy's own iris
patches). `build.sh` uses a base only if the base, built as is, gives code identical (objdump md5) to the kernel's stock
`qcom-iris` module. Only then do the patches go on top. A kernel with no matching base keeps the stock module: you lose VA-API
decode, not the boot.

For a new kernel:

```bash
./prepare-iris-src.sh <krel> <omarchy-pkgs commit for that pkgrel> ./out-<pkgrel>
cp -r out-<pkgrel>/base bases/<krel>    # then bump pkgrel in qcom-iris-va-dkms/PKGBUILD and rebuild
```

`prepare-iris-src.sh` fetches vanilla `v<kver>` and the Omarchy patches pinned by commit, runs the same identity check, and
builds the patched module in `out-<pkgrel>/qcom-iris.ko`. `sudo ./swap-iris.sh patched` loads that module until the next
reboot (or `sudo ./swap-iris.sh stock`), so a new patch is tested before it goes into the package.

Once the DKMS module is installed, DKMS moves the stock module to `/var/lib/dkms/qcom-iris-va/original_module/<krel>/`.
`build.sh` (from pkgrel 2) and `prepare-iris-src.sh` look there too, so a DKMS rebuild for a kernel that already has the
module still finds the stock module to check the base against.

## TODO: hardware encode

Off on purpose. On this X13s the iris encoder hard-resets the whole laptop (no log, no panic) the moment the encode engine runs
its first frame. The session setup before that is fine. VA-API is not involved; plain V4L2 does it too. A one-step-per-boot bisect on 2026-12-10
ruled out ARP, runtime power collapse, the clock/voltage level, the CP/IOVA layout and the missing pixel stream ID 0x2a07, and the
gen2 firmware cannot run on Lenovo-fused hardware. Everything tried, with results and sources:
[docs/iris-encoder-reset.md](../docs/iris-encoder-reset.md).

- [ ] Keep `IRIS_VAAPI_ENCODE` unset and keep encoder patches out of `va-patches/` until the reset is understood.
- [ ] Next ideas, in the doc's section 9: the SMMU context-bank split once VPU2 gets the iommu subnode series, checking that
      the 0x2a07 SMR is programmed, a Lenovo-signed gen2 image, and a report to linux-arm-msm.
- [ ] Never use VA CQP, `BITRATE_PEAK` or P010/10-bit input on this gen1 firmware.