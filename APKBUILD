# Maintainer: Andreas H. <andi@blafasl.de>
pkgname=alpine-autoupdate
pkgver=0.0.1
pkgrel=0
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
        "$pkgdir"/usr/sbin/auto-update.sh
    install -Dm755 "$srcdir"/zz-auto-update \
        "$pkgdir"/etc/periodic/daily/zz-auto-update
}