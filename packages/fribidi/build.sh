# fribidi 1.0.18 (meson; không glib, không công cụ/test/docs). LGPL-2.1. Chưa build thử.
PKG_HOMEPAGE=https://github.com/fribidi/fribidi/
PKG_DESCRIPTION="Thuật toán hai chiều Unicode (Bidi)"
PKG_LICENSE="LGPL-2.1"
PKG_VERSION=1.0.18
PKG_REVISION=0
PKG_SRCURL="https://github.com/fribidi/fribidi/releases/download/v${PKG_VERSION}/fribidi-${PKG_VERSION}.tar.xz"
PKG_SHA256=1de5e8073d035388b71d0b2d452b1da1f8caeea8a7702997b401fe1b6250727f
PKG_DEPENDS=""

pkg_configure() { meson_android "$SRC_DIR" -Ddocs=false -Dtests=false -Dbin=false; }
pkg_make() { meson_make; }
pkg_make_install() { meson_install; }
