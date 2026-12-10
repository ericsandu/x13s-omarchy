# Maintainer: ericsandu
pkgname=x13s-omarchy
pkgver=1.3.2
pkgrel=3
pkgdesc='ThinkPad X13s (SC8280XP) machine fixes for Omarchy: pinned Wi-Fi/BT addresses, lid, camera, modem, virtual webcam'
arch=('aarch64')
url='https://github.com/ericsandu/x13s-omarchy'
license=('MIT' 'GPL-2.0-only')
depends=('systemd' 'bluez-utils' 'iproute2' 'dtc' 'gst-plugins-good' 'gst-plugin-libcamera' 'dkms' 'linux-omarchy-headers')
install=x13s-omarchy.install
optdepends=('modemmanager: WWAN modem (ships the FCC unlock link for 105b:e0c3)'
            'v4l2loopback-dkms: virtual webcam on /dev/video34 (x13s-webcam on|off)')
conflicts=('x13s-omarchy-local')

package() {
  local f="$startdir/files"
  install -Dm644 "$f/90-x13s-addresses.rules" "$pkgdir/usr/lib/udev/rules.d/90-x13s-addresses.rules"
  install -Dm644 "$f/x13s-btaddr@.service" "$pkgdir/usr/lib/systemd/system/x13s-btaddr@.service"
  install -Dm644 "$f/90-x13s-lid.conf" "$pkgdir/usr/lib/systemd/logind.conf.d/90-x13s-lid.conf"
  install -Dm644 "$f/90-x13s-nvme-wakeup.rules" "$pkgdir/usr/lib/udev/rules.d/90-x13s-nvme-wakeup.rules"
  install -Dm755 "$f/x13s-modem-sleep" "$pkgdir/usr/lib/systemd/system-sleep/x13s-modem-sleep"
  install -Dm644 "$f/90-x13s-sysrq.conf" "$pkgdir/usr/lib/sysctl.d/90-x13s-sysrq.conf"
  install -Dm644 "$f/x13s-camss.conf" "$pkgdir/usr/lib/tmpfiles.d/x13s-camss.conf"
  install -Dm644 "$f/x13s-v4l2loopback.conf" "$pkgdir/usr/lib/modprobe.d/x13s-v4l2loopback.conf"
  install -Dm644 "$f/x13s-v4l2loopback.modules" "$pkgdir/usr/lib/modules-load.d/x13s-v4l2loopback.conf"
  install -Dm644 "$f/x13s-webcam.service" "$pkgdir/usr/lib/systemd/user/x13s-webcam.service"
  install -Dm755 "$f/x13s-webcam" "$pkgdir/usr/bin/x13s-webcam"
  install -Dm755 "$f/webcam-pipeline" "$pkgdir/usr/lib/x13s-omarchy/webcam-pipeline"
  install -Dm755 "$f/set-wifi-mac" "$pkgdir/usr/lib/x13s-omarchy/set-wifi-mac"
  install -Dm755 "$f/set-bt-addr" "$pkgdir/usr/lib/x13s-omarchy/set-bt-addr"
  install -Dm644 "$f/addresses.sh" "$pkgdir/usr/lib/x13s-omarchy/addresses.sh"
  install -Dm755 "$f/patch-dtb-ec" "$pkgdir/usr/lib/x13s-omarchy/patch-dtb-ec"
  # Out-of-tree X13s EC driver (Fn keys), built by DKMS for every installed kernel.
  local d="$pkgdir/usr/src/x13s-ec-$pkgver"
  install -Dm644 "$startdir/dkms/x13s-ec/x13s-ec.c" "$d/x13s-ec.c"
  install -Dm644 "$startdir/dkms/x13s-ec/Kbuild" "$d/Kbuild"
  install -Dm644 "$startdir/dkms/x13s-ec/dkms.conf" "$d/dkms.conf"
  install -Dm755 "$f/patch-dtb" "$pkgdir/usr/lib/x13s-omarchy/patch-dtb"
  install -Dm644 "$f/addresses.conf.example" "$pkgdir/usr/share/x13s-omarchy/addresses.conf.example"
  install -Dm644 "$startdir/LICENSE" "$pkgdir/usr/share/licenses/$pkgname/LICENSE"
  # ModemManager also reads FCC unlock links from /usr/lib/ModemManager/fcc-unlock.d.
  install -dm755 "$pkgdir/usr/lib/ModemManager/fcc-unlock.d"
  ln -s /usr/share/ModemManager/fcc-unlock.available.d/105b:e0c3 \
    "$pkgdir/usr/lib/ModemManager/fcc-unlock.d/105b:e0c3"
}
