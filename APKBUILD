# Maintainer: Andreas H. <andi@blafasl.de>
pkgname=alpine-autoupdate
pkgver=0.1.0
pkgrel=3
pkgdesc="Naechtliches Alpine-Update mit Dienst- und Reboot-Automatik"
url="https://github.com/andi-blafasl/alpine-autoupdate"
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
bf3bdb9ab290e8185f6bde9d6b3517271b6969c5cfb7d747e821c60ba5e7799122ac1f3b3085c375bb403a8def1adbf0ee635ffdd124da2f193ca117c5d52945  auto-update.sh
79baed3b0e96e2d540b95a6eaa121095d94b02e70ac85ffe45ecc1f7aadbeda01824d4d30697c5f83c2e6744972b142617169a92bd8e70a049dbab22fe557a0f  zz-auto-update
b84a364afe82ee8ae7522135c15ba2f891845773c441b6aad842fd3c2d3589822455413865098f69c32050971642a1ee1bc0643a6d846fee6b82153e54052694  auto-update.confd
"
