# brotli 1.2.1 theo Termux (cmake). Chưa build thử.
PKG_HOMEPAGE=https://github.com/google/brotli
PKG_DESCRIPTION="Thuật toán nén brotli (thư viện và công cụ dòng lệnh)"
PKG_LICENSE="MIT"
PKG_VERSION=1.2.1
PKG_REVISION=0
PKG_SRCURL="https://github.com/google/brotli/archive/refs/tags/v${PKG_VERSION}.tar.gz"
PKG_SHA256=98d35d11a78dc453aebb7d10c3748f3f73ff78c8267c0dc697b8631f67bf7e8f
PKG_DEPENDS=""

pkg_configure() { cmake_android "$SRC_DIR" -DBUILD_SHARED_LIBS=ON -DBROTLI_DISABLE_TESTS=ON; }
pkg_post_install() { mkdir -p share/man/man1 share/man/man3; cp "$SRC_DIR/docs/brotli.1" share/man/man1/; cp "$SRC_DIR"/docs/*.3 share/man/man3/; }
