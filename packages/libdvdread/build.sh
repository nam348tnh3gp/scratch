# libdvdread 7.1.1 theo Termux (meson). GPL-2.0. Chưa build thử.
PKG_HOMEPAGE=https://code.videolan.org/videolan/libdvdread
PKG_DESCRIPTION="Thư viện đọc đĩa DVD"
PKG_LICENSE="GPL-2.0"
PKG_VERSION=7.1.1
PKG_REVISION=0
PKG_SRCURL="https://code.videolan.org/videolan/libdvdread/-/archive/${PKG_VERSION}/libdvdread-${PKG_VERSION}.tar.gz"
PKG_SHA256=01a690d1b442dfbbf66e5bbe58604ddc42d5aba4334b7c9680d9d4dbd116c74d
PKG_DEPENDS=""

pkg_configure() { meson_android "$SRC_DIR"; }
pkg_make() { meson_make; }
pkg_make_install() { meson_install; }
