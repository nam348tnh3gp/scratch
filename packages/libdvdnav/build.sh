# libdvdnav 7.0.0 theo Termux (meson). GPL-2.0. Chưa build thử.
PKG_HOMEPAGE=https://www.videolan.org/developers/libdvdnav.html
PKG_DESCRIPTION="Thư viện điều hướng menu DVD"
PKG_LICENSE="GPL-2.0"
PKG_VERSION=7.0.0
PKG_REVISION=0
PKG_SRCURL="https://code.videolan.org/videolan/libdvdnav/-/archive/${PKG_VERSION}/libdvdnav-${PKG_VERSION}.tar.gz"
PKG_SHA256=15d28086937647a95c3d6b083f0a86678cd4dd428914e319c64adf52cadec786
PKG_DEPENDS="libdvdread"

pkg_configure() { meson_android "$SRC_DIR"; }
pkg_make() { meson_make; }
pkg_make_install() { meson_install; }
