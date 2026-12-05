# xvidcore 1.3.7 theo Termux: nguồn ở build/generic, build trong cây nguồn; i686 tắt assembly. GPL-2.0. Chưa build thử.
PKG_HOMEPAGE=https://www.xvid.com/
PKG_DESCRIPTION="Thư viện MPEG-4 chất lượng cao Xvid"
PKG_LICENSE="GPL-2.0"
PKG_VERSION=1.3.7
PKG_REVISION=0
PKG_SRCURL="https://downloads.xvid.com/downloads/xvidcore-${PKG_VERSION}.tar.gz"
PKG_SHA256=abbdcbd39555691dd1c9b4d08f0a031376a3b211652c0d8b3b8aa9be1303ce2d
PKG_DEPENDS=""
PKG_BUILD_IN_SRC=1

pkg_configure() {
  local extra=()
  [ "$ARCH" = i686 ] && extra=(--disable-assembly)
  cd "$SRC_DIR/build/generic"
  ./configure --prefix="$SCRATCH_PREFIX" --host="$HOST_TRIPLE" --build="$(gcc -dumpmachine)" "${extra[@]}" \
    || die "xvidcore: configure thất bại"
}
pkg_make() { cd "$SRC_DIR/build/generic" && make -j"$JOBS"; }
pkg_make_install() {
  cd "$SRC_DIR/build/generic" && make install DESTDIR="$STAGE"
  # không có libxvidcore.a cần thiết; giữ nguyên như Termux
}
