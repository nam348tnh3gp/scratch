# Gói thử: thư viện tĩnh nhỏ, kiểm tra DEPROOT (header + lib cho gói sau).
PKG_DESCRIPTION="thư viện thử cho selftest"
PKG_VERSION=1.0
PKG_SRCURL="file://$TEST_TARBALLS/libgreet-1.0.tar.gz"
PKG_SHA256="$(sha256sum "$TEST_TARBALLS/libgreet-1.0.tar.gz" | cut -d' ' -f1)"
PKG_BUILD_IN_SRC=1
pkg_configure() { :; }
pkg_make_install() { make install PREFIX="$SCRATCH_PREFIX" DESTDIR="$STAGE"; }
