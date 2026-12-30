# x13s-omarchy

Machine fixes for running [Omarchy](https://omarchy.org) 4.6 (Snapdragon build, `linux-omarchy` 7.3.x) on a Lenovo ThinkPad X13s Gen 1 (SC8280XP, 21BX/21BY). Tested on one 21BX only.

Everything ships as one pacman package that installs under `/usr/lib`, so `pacman -R x13s-omarchy` removes every fix and nothing touches `/etc` behind pacman's back.

## What it fixes

| Area | Problem | Fix |
|---|---|---|
| Wi-Fi MAC | The WCN6855 has no OTP address, so the kernel picks a random MAC on every boot | The MAC the kernel picks on the first boot is kept and applied from then on (udev rule). `WIFI_MAC` in `/etc/x13s-omarchy/addresses.conf` overrides it. |
| Bluetooth address | The controller registers unconfigured, with no address | A random address is generated once and kept. A boot hook writes it into the device tree so the first setup configures the controller; with no hook run, `x13s-btaddr@.service` sets it with `btmgmt` after boot (see below). `BT_ADDR` in the same file overrides it. |
| Embedded controller | linux-omarchy has neither the EC node nor a driver, so mic mute (Fn+F4), F7-F12, Fn+PrtSc and Fn+Esc emit nothing and the power light stays steady in suspend | `patch-dtb-ec` boot hook adds the EC node (enables `i2c8`, interrupt on GPIO103, power-state line on GPIO176), and the `x13s-ec` DKMS module binds to it (`lenovo,thinkpad-x13s-ec`) |
| Suspend | On 7.3 s2idle hangs or reboots on resume. The cause is the NVMe's PCIe link being powered down in system sleep (shown by the test below, not by a log line). With `power/wakeup` on the NVMe set to `disabled`, suspend hangs; with `enabled`, it resumes. The `qcom-pcie ... Timeout waiting for L2 entry!` line is not that evidence: it is logged for the Wi-Fi controller (`1c00000.pcie`) on every suspend, including ones that resume. The same host code is in the 7.0 tree, where suspend worked for the reporter; why it fails on 7.3 is not established (the DTS moved PERST#/WAKE# to the root-port nodes between the two) | udev rule enables `power/wakeup` on the NVMe, which makes the PCIe host keep that link up (a wakeup-enabled endpoint without PME from D3cold blocks the power-down); Wi-Fi and modem links still power down |
| Lid | Closing the lid should suspend on battery and only lock on AC | logind drop-in: `suspend` on battery, `ignore` on external power and when docked (Omarchy's lid binding locks) |
| Camera | Works once per boot unless camss stays powered | tmpfiles rule holds `camss` runtime PM on |
| Virtual webcam | Apps without PipeWire camera support need a V4L2 device | `/dev/video34` (v4l2loopback), fed from libcamera only while you run `x13s-webcam on`; software debayering keeps the CPU busy, so it is off by default |
| Modem | The Foxconn X55 (`105b:e0c3`) needs the FCC unlock | link into ModemManager's `fcc-unlock.d` (needs `modemmanager`) |
| Video decode | Apps log `vaInitialize failed` and decode in software: no VA-API backend exists for the Iris block, and the VA driver needs iris patches that upstream only has for HFI gen2 | Two separate packages in [`video/`](video/README.md): `qcom-iris-va-dkms` (patched `qcom-iris`, gen1 port) and `qcom-va-driver` (decode only). Not part of `x13s-omarchy` itself |

## Addresses

Nothing needs configuring. The first time a helper runs it keeps its address in `/var/lib/x13s-omarchy/addresses.conf`, a file the package does not own, so updates and reinstalls keep the same addresses and DHCP reservations and Bluetooth pairings survive them. The Wi-Fi MAC kept is the one the kernel assigned on that boot. The Bluetooth address is random, with the locally-administered bit set and the multicast bit clear. A Bluetooth address that was never IEEE-assigned works but is not a registered one.

To use your own, such as the ones Windows had, put them in `/etc/x13s-omarchy/addresses.conf`; lines there win:

```
WIFI_MAC=02:00:00:00:00:01
BT_ADDR=02:00:00:00:00:02
```

## Fn keys, sleep light and keyboard backlight

`dkms/x13s-ec` is [ironrobin's](https://codeberg.org/ironrobin/aarch64) X13s EC driver (v6 series, Alex Robinson, GPL-2.0), built by DKMS for each installed kernel. It tells the EC about system sleep (register `0x80` and GPIO176), so the power light breathes in suspend, and drives the keyboard backlight (Fn+Space is handled by the EC itself and only reported as a brightness change). This package adds an input device with the key map of the linux-x13s 7.0 driver: `KEY_MICMUTE` (Fn+F4), `KEY_SWITCHVIDEOMODE` (F7), `KEY_RFKILL` (F8), `KEY_PHONE` (F10), `KEY_SUSPEND` (F11), `KEY_FAVORITES` (F12), `KEY_SYSRQ` (Fn+PrtSc) and `KEY_FN_ESC`.

Releases up to 1.3.3 described GPIO176 as the interrupt. The keys worked, but the interrupt fired continuously (about 88 per second) and the light never breathed. After installing or upgrading, run `sudo omarchy-boot-rebuild` and reboot; the hook rewrites the old node. A newer linux-omarchy that describes the EC itself is left alone by the hook; if it ships the upstream driver, which has no Fn keys, check which driver bound.

## Modem and sleep

On 7.3 the PCIe host powers the modem's link down in sleep while `mhi-pci-generic` is bound, which ends in `Failed to move to state SHUTDOWN Process from: M3`, a lost modem and, left alone, a modem that never comes back before reboot. The modem cold boots on resume: first a stale mission-mode device, then about 35 s later the bootloader device `105b:e0c1`, which no driver binds. `/usr/lib/systemd/system-sleep/x13s-modem-sleep` removes the modem before sleep (a clean MHI shutdown) and, after resume, a background unit waits until the `e0c1` device has sat still for 10 s and resets it once with remove and rescan; the modem is back in about 65 s. Resetting it earlier catches the modem mid-boot and ended in `firmware crashed` and a hard reset, so the hook only ever touches a settled `e0c1` device. Keeping the modem's power with `power/wakeup` does not help (the modem still cold boots). A suspend takes the modem offline for about a minute.

## Webcam

PipeWire already offers the camera to apps that use it (browsers through the portal, for example). For apps that only read V4L2 (Zoom, Discord, OBS), `x13s-webcam on` starts a user service that feeds the camera into `/dev/video34`, shown as "x13s". `x13s-webcam off` stops it; `toggle` and `status` also work. Size and rate come from `/etc/x13s-omarchy/webcam.conf` (`WEBCAM_WIDTH`, `WEBCAM_HEIGHT`, `WEBCAM_FPS`); the default is 1280x720 at 30 fps. libcamera debayers on the CPU: about 13 % of one core at 720p and 26 % at 1080p on an X13s, which is why nothing runs until you ask.

`camss` itself stays powered all the time (tmpfiles rule) and must: after its first power-down on `linux-omarchy` 7.3.6 it cannot power up again (`titan_top_gdsc status stuck at 'off'`, `Failed to power up pipeline: -110`, then an SMMU context fault if the driver is reloaded), and only a reboot recovers the camera. Do not set its `power/control` to `auto`.

## Install

```bash
git clone https://github.com/ericsandu/x13s-omarchy
cd x13s-omarchy
makepkg -f
sudo pacman -U x13s-omarchy-*.pkg.tar.*

sudo omarchy-boot-rebuild   # writes the Bluetooth address into the device tree; then reboot
```

Take a snapper snapshot before installing (`sudo snapper -c root create -d "x13s-omarchy"`).

## Bluetooth address

The WCN6855 has no persistent address and starts unconfigured. Every X13s guide (Debian on aarch64-laptops.github.io, Arch Linux ARM) sets it after boot with a udev rule that starts a service running `sleep 5 && btmgmt public-addr ...`. This package does that as a fallback, and avoids it when it can: `/usr/lib/x13s-omarchy/patch-dtb` is linked into `/etc/boot/hooks/pre.d`, which Omarchy runs before every boot image build. It writes `local-bd-address` into the X13s device tree (`/boot/dtbs/linux-omarchy/qcom/sc8280xp-lenovo-thinkpad-x13s.dtb`), so the kernel configures the controller during its first setup. No second setup, no delay, and `x13s-btaddr@.service` does nothing when the property is there.

Run `sudo omarchy-boot-rebuild` once after installing. The hook patches the tree again after a kernel update replaces it, never stops an image build, and only touches one property. `sudo pacman -S linux-omarchy-dtbs && sudo omarchy-boot-rebuild` restores the stock tree.

### Fallback timing

Setting the address makes the kernel set the controller up a second time. On one cold boot with `linux-omarchy` 7.3.6, doing that 5 s after the controller appeared left the WCN6855 in a loop: the second setup logged `unexpected event for opcode` with garbage opcodes and `Failed to send TLV segment (-110)`, then every later setup ended in a hardware-error event and the driver crashed the chip on purpose (`crash the soc to collect controller dump`, about every 3.5 s). `bluetoothd` reported `Not Powered`, and disabling devcoredump did not stop it.

I could not reproduce it afterwards. Re-probing the serial device at runtime and setting the address after 0, 1, 3, 5, 10 and 30 s, with bluetoothd running or stopped, was clean every time, and so was the real udev-to-systemd chain. A later cold boot with the 30 s wait was clean as well. So the wait is a precaution that worked on the boots tried, not a proven fix, and the root cause is unknown. If you see the loop, `echo serial0-0 | sudo tee /sys/bus/serial/drivers/hci_uart_qca/unbind` and then `.../bind` re-probes the controller without a reboot.

## Hardware video decode

H.264, HEVC and VP9 decode through VA-API, bit-exact with software decoding. Build and install the two packages in [`video/`](video/README.md). Hardware **encode** is switched off: it hard-resets the X13s.

## TODO

- [ ] Hardware video encode. The iris encoder resets the SoC as soon as the engine runs its first frame. Kept off until the cause is found; attempts, results and next ideas: [docs/iris-encoder-reset.md](docs/iris-encoder-reset.md).

## Boot configuration (not packaged)

The X13s panel stays dark at the LUKS prompt without two drop-ins. They live under `/etc` and are not part of the package, so copy them by hand and rebuild:

```bash
sudo cp boot/cmdline-x13s-display.conf /etc/cmdline.d/x13s-display.conf
sudo cp boot/mkinitcpio-omarchy-x13s.conf /etc/mkinitcpio.conf.d/omarchy-x13s.conf
sudo omarchy-boot-rebuild
```

`msm.edp_msa_ignore=0` works around the blank panel in [omacom/omarchy-pkgs#4947](https://github.com/omacom/omarchy-pkgs/issues/4947). A kernel that carries the MSA-timing patch for single-mode eDP panels may not need it. Check before keeping the flag.

## Still broken on `linux-omarchy` 7.3

| Gap | Symptom | Where it is tracked |
|---|---|---|
| EC | No Fn keys, sleep light or keyboard backlight without this package | [omacom/omarchy-pkgs#6664](https://github.com/omacom/omarchy-pkgs/issues/6664) |
| s2idle | Suspend hangs at entry | [omacom/omarchy#18983](https://github.com/omacom/omarchy/issues/18983) |

## Conflicts

`conflicts=('x13s-omarchy-local')`: this is the public version of a private package of the same fixes, so only one can be installed.

## License

MIT
