# vid.stab 1.1.2 theo Termux (SSE2 tắt, không OpenMP). GPL-2.0. Chưa build thử.
PKG_HOMEPAGE=https://github.com/georgmartius/vid.stab
PKG_DESCRIPTION="Thư viện ổn định hình video"
PKG_LICENSE="GPL-2.0"
PKG_VERSION=1.1.2
PKG_REVISION=0
PKG_SRCURL="https://github.com/georgmartius/vid.stab/archive/refs/tags/v${PKG_VERSION}.tar.gz"
PKG_SHA256=96db34d48a9e3aa13736a48744b56dfb76731ac9bb5193c716de8534c9fd709d
PKG_DEPENDS=""

pkg_configure() { cmake_android "$SRC_DIR" -DBUILD_SHARED_LIBS=ON -DUSE_OMP=OFF -DSSE2_FOUND=OFF; }
