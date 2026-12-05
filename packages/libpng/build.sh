# libpng 1.6.59 theo Termux (cmake, bỏ pngfix/png-fix-itxt). Chưa build thử.
PKG_HOMEPAGE=http://www.libpng.org/pub/png/libpng.html
PKG_DESCRIPTION="Thư viện PNG chính thức"
PKG_LICENSE="Libpng"
PKG_VERSION=1.6.59
PKG_REVISION=0
PKG_SRCURL="https://github.com/pnggroup/libpng/archive/refs/tags/v${PKG_VERSION}.tar.gz"
PKG_SHA256=2540302a1844ad2b2b501977abecfa850f265f97b78f065a712ab4074a89f5b5
PKG_DEPENDS=""

pkg_configure() { cmake_android "$SRC_DIR" -DPNG_SHARED=ON -DPNG_STATIC=OFF -DPNG_TESTS=OFF -DPNG_TOOLS=OFF -DPNG_FRAMEWORK=OFF; }
