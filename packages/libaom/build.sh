# libaom 3.15.3 theo Termux (patch: NEON luôn bật trên arm, bỏ cpu-features). Bỏ công cụ/tài liệu/ví dụ. Chưa build thử.
PKG_HOMEPAGE=https://aomedia.org/
PKG_DESCRIPTION="Codec video AV1 (libaom)"
PKG_LICENSE="BSD-2-Clause"
PKG_VERSION=3.15.3
PKG_REVISION=0
PKG_SRCURL="https://storage.googleapis.com/aom-releases/libaom-${PKG_VERSION}.tar.gz"
PKG_SHA256=12c01dc731ed7b5a999e28120b45bf58a002ba3435a4ba2cfbc1e084a27c9c04
PKG_DEPENDS=""

pkg_configure() {
  cmake_android "$SRC_DIR" -DBUILD_SHARED_LIBS=ON -DENABLE_DOCS=OFF -DENABLE_EXAMPLES=OFF -DENABLE_TOOLS=OFF \
    -DENABLE_TESTS=OFF -DENABLE_TESTDATA=OFF -DCONFIG_RUNTIME_CPU_DETECT=1 -DCMAKE_INSTALL_INCLUDEDIR=include
}
