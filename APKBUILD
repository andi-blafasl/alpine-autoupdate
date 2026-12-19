# Maintainer: Andreas H. <andi@blafasl.de>
pkgname=alpine-autoupdate
pkgver=0.1.0
pkgrel=2
pkgdesc="Naechtliches Alpine-Update mit Dienst- und Reboot-Automatik"
url="https://blafasl.de"
arch="noarch"
license="MIT"
depends="openrc busybox"
install="$pkgname.post-install"
backup="etc/conf.d/auto-update"
options="!check"
source="auto-update.sh zz-auto-update auto-update.confd"
builddir="$srcdir"

package() {
    install -Dm700 "$srcdir"/auto-update.sh \
        "$pkgdir"/usr/sbin/auto-update.sh
    install -Dm755 "$srcdir"/zz-auto-update \
        "$pkgdir"/etc/periodic/daily/zz-auto-update
    install -Dm644 "$srcdir"/auto-update.confd \
        "$pkgdir"/etc/conf.d/auto-update
}

sha512sums="
e172f63096d9154d40edb19ad31206dadf5f654a5d1d8445826d358a634ca0dc767f3962002e5b1a3a4e036cc87929be54ac67f8cd7c338eeb842ca93453f239  auto-update.sh
7702e94c2dd24391f054be97b3623c148ea30b4024e5354d390dfa8e2e26afebbcb94bae6c29dc0e3bbbf9d7a72444fe83592c13a1db8ad0c7da5d73f816623d  zz-auto-update
b84a364afe82ee8ae7522135c15ba2f891845773c441b6aad842fd3c2d3589822455413865098f69c32050971642a1ee1bc0643a6d846fee6b82153e54052694  auto-update.confd
"