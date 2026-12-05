# SRT 1.5.7 theo Termux (patch pkg-config libdir tuyệt đối). Chỉ thư viện. MPL-2.0. Chưa build thử.
PKG_HOMEPAGE=https://github.com/Haivision/srt
PKG_DESCRIPTION="Giao thức truyền tải tin cậy an toàn SRT"
PKG_LICENSE="MPL-2.0"
PKG_VERSION=1.5.7
PKG_REVISION=0
PKG_SRCURL="https://github.com/Haivision/srt/archive/refs/tags/v${PKG_VERSION}.tar.gz"
PKG_SHA256=017cd1e437ef2073a4dd10ddf7b55e86bc3d6ebac0393d13bd22f6a57055d32b
PKG_DEPENDS="openssl"

pkg_configure() {
  cmake_android "$SRC_DIR" -DCMAKE_INSTALL_LIBDIR="$SCRATCH_PREFIX/lib" -DCMAKE_INSTALL_INCLUDEDIR=include \
    -DUSE_GNUTLS=OFF -DENABLE_STATIC=OFF -DENABLE_SHARED=ON -DENABLE_APPS=OFF -DENABLE_TESTING=OFF -DENABLE_UNITTESTS=OFF \
    -DOPENSSL_ROOT_DIR="$DEPROOT"
}
