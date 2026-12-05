# libudfread 1.2.0 theo Termux (meson). LGPL-2.1. Chưa build thử.
PKG_HOMEPAGE=https://code.videolan.org/videolan/libudfread/
PKG_DESCRIPTION="Thư viện đọc hệ tập tin UDF"
PKG_LICENSE="LGPL-2.1"
PKG_VERSION=1.2.0
PKG_REVISION=0
PKG_SRCURL="https://code.videolan.org/videolan/libudfread/-/archive/${PKG_VERSION}/libudfread-${PKG_VERSION}.tar.gz"
PKG_SHA256=adcce1190925f9d35a477757c5e3f0e221315d14d3d45b4ae62540ea0925f877
PKG_DEPENDS=""

pkg_configure() { meson_android "$SRC_DIR"; }
pkg_make() { meson_make; }
pkg_make_install() { meson_install; }
