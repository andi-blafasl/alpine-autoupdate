# Maintainer: Andreas H. <andi@blafasl.de>
pkgname=alpine-autoupdate
pkgver=0.1.0
pkgrel=0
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
        "$pkgdir"/usr/local/sbin/auto-update.sh
    install -Dm755 "$srcdir"/zz-auto-update \
        "$pkgdir"/etc/periodic/daily/zz-auto-update
    install -Dm644 "$srcdir"/auto-update.confd \
        "$pkgdir"/etc/conf.d/auto-update
}

sha512sums="
357f5c0892ecbfef24cc4b9a0c6d021dd84c3a9617233e6e1e0d058595e1117849f23a9b51ad30492c14cfb5de659eeb68ddc6d4e2bc2860d8f216a1ed613d9b  auto-update.sh
aeb108aec760743c622098d9e6c954726d5ab596830f3fd6474b970d57e846067e067f5bf4b5dd868e64d4fd1eef655b65938036c5a3aaf010e0c1a0a174a2e7  zz-auto-update
b84a364afe82ee8ae7522135c15ba2f891845773c441b6aad842fd3c2d3589822455413865098f69c32050971642a1ee1bc0643a6d846fee6b82153e54052694  auto-update.confd
"