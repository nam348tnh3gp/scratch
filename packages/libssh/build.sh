# libssh 0.12.2 theo Termux (2 patch: đường dẫn prefix, strerror_r của bionic). LGPL-2.1. Chưa build thử.
PKG_HOMEPAGE=https://www.libssh.org/
PKG_DESCRIPTION="Thư viện SSH gọn nhẹ"
PKG_LICENSE="LGPL-2.1"
PKG_VERSION=0.12.2
PKG_REVISION=0
PKG_SRCURL="https://www.libssh.org/files/${PKG_VERSION%.*}/libssh-$PKG_VERSION.tar.xz"
PKG_SHA256=49560f677d96e3706a904ac2de1116e25f3680937d51e5c92198fcba4a1c1e9f
PKG_DEPENDS="openssl"

pkg_configure() {
  local CMAKE_EXTRA_CFLAGS="-D_GNU_SOURCE"; export CMAKE_EXTRA_CFLAGS
  cmake_android "$SRC_DIR" -DBUILD_SHARED_LIBS=ON -DHAVE_ARGP_H=OFF -DWITH_GSSAPI=OFF -DWITH_EXAMPLES=OFF \
    -DUNIT_TESTING=OFF -DCLIENT_TESTING=OFF -DSERVER_TESTING=OFF -DOPENSSL_ROOT_DIR="$DEPROOT"
}
