# SVT-AV1 4.3.0 theo Termux. Chỉ bộ mã hoá (libSvtAv1Enc). Chưa build thử.
PKG_HOMEPAGE=https://gitlab.com/AOMediaCodec/SVT-AV1
PKG_DESCRIPTION="Bộ mã hoá AV1 SVT-AV1"
PKG_LICENSE="BSD-3-Clause-Clear"
PKG_VERSION=4.3.0
PKG_REVISION=0
PKG_SRCURL="https://gitlab.com/AOMediaCodec/SVT-AV1/-/archive/v${PKG_VERSION}/SVT-AV1-v${PKG_VERSION}.tar.gz"
PKG_SHA256=95ce8fc2381ba707e65ac8b9b2e165915bfbe9cd4d2f7b0f58d64ce31bd98f6d
PKG_DEPENDS=""

pkg_patch() {
  local v; v=$(sed -En 's/^project\(svt-av1 VERSION ([0-9]+).([0-9]+).([0-9]+)$/\1/p' CMakeLists.txt)
  [ "$v" = 4 ] || die "svt-av1: SOVERSION $v != 4"
}
pkg_configure() {
  local CMAKE_EXTRA_LDFLAGS="-lm"; [ "$ARCH" = x86_64 ] && CMAKE_EXTRA_LDFLAGS="-lm -llog"; export CMAKE_EXTRA_LDFLAGS
  cmake_android "$SRC_DIR" -DBUILD_SHARED_LIBS=ON -DBUILD_APPS=OFF -DBUILD_DEC=OFF -DCMAKE_OUTPUT_DIRECTORY="$BUILD_DIR"
}
