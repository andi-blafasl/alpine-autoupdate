# Maintainer: Andreas H. <andi@blafasl.de>
pkgname=alpine-autoupdate
pkgver=0.0.1
pkgrel=1
pkgdesc="Naechtliches Alpine-Update mit Dienst- und Reboot-Automatik"
url="https://blafasl.de"
arch="noarch"
license="MIT"
depends="openrc busybox"
install="$pkgname.post-install"
options="!check"
source="auto-update.sh zz-auto-update"
builddir="$srcdir"

package() {
    install -Dm700 "$srcdir"/auto-update.sh \
        "$pkgdir"/usr/local/sbin/auto-update.sh
    install -Dm755 "$srcdir"/zz-auto-update \
        "$pkgdir"/etc/periodic/daily/zz-auto-update
}

sha512sums="
80a38b5646c51e782a2af61ce7893a58d4224af5ccfabed68c0941d1eef7b77a858d13b4756ff6bdfef1eeb18198676163886bb10a1c2f4d2b906303aab460d2  auto-update.sh
e9eb113fcd7b86e494db7053afe1538c8e3272f2c393ca3aa3b56c3602a80ae77d22f7ade5efcb59d154275de169903b6ac058638a86eb242094214604c76273  zz-auto-update
"