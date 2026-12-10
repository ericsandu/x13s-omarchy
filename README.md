# x13s-omarchy

Machine fixes for running [Omarchy](https://omarchy.org) 4.6 (Snapdragon build, `linux-omarchy` 7.3.x) on a Lenovo ThinkPad X13s Gen 1 (SC8280XP, 21BX/21BY). Tested on one 21BX only.

Everything ships as one pacman package that installs under `/usr/lib`, so `pacman -R x13s-omarchy` removes every fix and nothing touches `/etc` behind pacman's back.

## What it fixes

| Area | Problem | Fix |
|---|---|---|
| Wi-Fi MAC | The WCN6855 has no OTP address, so the kernel picks a random MAC on every boot | udev rule sets `WIFI_MAC` from `/etc/x13s-omarchy/addresses.conf` |
| Bluetooth | The controller registers unconfigured, with no address | `x13s-btaddr@.service` sets `BT_ADDR` from the same file, after bluetoothd is up and 30 s after the controller appears (see below) |
| Lid | s2idle hangs at entry on 7.3 | logind ignores the lid switch, so closing it only locks (Omarchy's lid binding) |
| Camera | Works once per boot unless camss stays powered | tmpfiles rule holds `camss` runtime PM on |
| Virtual webcam | Apps need a V4L2 device fed from libcamera | `/dev/video34` through v4l2loopback (`v4l2loopback-dkms`) |
| Modem | The Foxconn X55 (`105b:e0c3`) needs the FCC unlock | link into ModemManager's `fcc-unlock.d` (needs `modemmanager`) |

Both addresses are optional. With no `addresses.conf`, the rule and the service do nothing.

## Install

```bash
git clone https://github.com/ericsandu/x13s-omarchy
cd x13s-omarchy
makepkg -f
sudo pacman -U x13s-omarchy-*.pkg.tar.*

sudo install -d /etc/x13s-omarchy
sudo cp /usr/share/x13s-omarchy/addresses.conf.example /etc/x13s-omarchy/addresses.conf
sudoedit /etc/x13s-omarchy/addresses.conf   # then reboot
```

Take a snapper snapshot before installing (`sudo snapper -c root create -d "x13s-omarchy"`). Use addresses that are unique on your network, never one copied from another device.

## Bluetooth address timing

Setting the address makes the kernel set the controller up a second time. On one cold boot with `linux-omarchy` 7.3.6, doing that 5 s after the controller appeared left the WCN6855 in a loop: the second setup logged `unexpected event for opcode` with garbage opcodes and `Failed to send TLV segment (-110)`, then every later setup ended in a hardware-error event and the driver crashed the chip on purpose (`crash the soc to collect controller dump`, about every 3.5 s). `bluetoothd` reported `Not Powered`, and disabling devcoredump did not stop it.

I could not reproduce it afterwards. Re-probing the serial device at runtime and setting the address after 0, 1, 3, 5, 10 and 30 s, with bluetoothd running or stopped, was clean every time, and so was the real udev-to-systemd chain. A later cold boot with the 30 s wait was clean as well. So the wait is a precaution that worked on the boots tried, not a proven fix, and the root cause is unknown. If you see the loop, `echo serial0-0 | sudo tee /sys/bus/serial/drivers/hci_uart_qca/unbind` and then `.../bind` re-probes the controller without a reboot.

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
| EC keys | F4 mic mute, F7 to F12 and the camera shutter do nothing: the EC driver has no X13s id or device-tree node | not filed yet |
| s2idle | Suspend hangs at entry | [omacom/omarchy#18983](https://github.com/omacom/omarchy/issues/18983) |

## Conflicts

`conflicts=('x13s-omarchy-local')`: this is the public version of a private package of the same fixes, so only one can be installed.

## License

MIT
