# libsoxr 0.1.3 theo Termux (patch: -lm cho liblsr). Tắt OpenMP/ví dụ/test. LGPL-2.1. Chưa build thử.
PKG_HOMEPAGE=https://sourceforge.net/projects/soxr/
PKG_DESCRIPTION="Thư viện đổi tần số lấy mẫu chất lượng cao"
PKG_LICENSE="LGPL-2.1"
PKG_VERSION=0.1.3
PKG_REVISION=0
PKG_SRCURL="https://downloads.sourceforge.net/project/soxr/soxr-${PKG_VERSION}-Source.tar.xz"
PKG_SHA256=b111c15fdc8c029989330ff559184198c161100a59312f5dc19ddeb9b5a15889
PKG_DEPENDS=""

pkg_configure() {
  cmake_android "$SRC_DIR" -DBUILD_SHARED_LIBS=ON -DWITH_OPENMP=OFF -DBUILD_TESTS=OFF -DBUILD_EXAMPLES=OFF -DWITH_LSR_BINDINGS=OFF
}
