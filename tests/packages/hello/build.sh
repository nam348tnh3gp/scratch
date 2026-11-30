# Gói thử: dùng patch có @SCRATCH_PREFIX@, phụ thuộc libgreet, có script shebang /usr/bin/env.
PKG_DESCRIPTION="chương trình thử cho selftest"
PKG_VERSION=1.0
PKG_REVISION=2
PKG_DEPENDS="libgreet"
PKG_SRCURL="file://$TEST_TARBALLS/hello-1.0.tar.gz"
PKG_SHA256="$(sha256sum "$TEST_TARBALLS/hello-1.0.tar.gz" | cut -d' ' -f1)"
PKG_BUILD_IN_SRC=1
pkg_configure() { :; }
pkg_patch() {
  sed_checked hello.c -e "s|\"/tmp/hello.tmp\"|\"$SCRATCH_PREFIX/tmp/hello.tmp\"|"
}
pkg_make_install() { make install PREFIX="$SCRATCH_PREFIX" DESTDIR="$STAGE"; }
