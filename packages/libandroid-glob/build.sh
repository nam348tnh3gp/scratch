# glob(3)/globfree(3) cho Android API < 28 (bionic chưa có) — mã nguồn glob.c/glob.h lấy từ Termux (BSD-3-Clause).
# util-linux (lsclocks) liên kết -landroid-glob. Chưa build thử.
PKG_HOMEPAGE=https://man7.org/linux/man-pages/man3/glob.3.html
PKG_DESCRIPTION="Thư viện glob(3) cho Android"
PKG_LICENSE="BSD-3-Clause"
PKG_VERSION=0.6
PKG_REVISION=3
PKG_NO_SOURCE=1
PKG_DEPENDS=""

pkg_configure() { :; }
pkg_make() {
  $CC $CFLAGS $CPPFLAGS -I"$PKG_DIR" -fPIC -c "$PKG_DIR/glob.c" -o glob.o
  $CC $LDFLAGS -shared glob.o -o libandroid-glob.so
  $AR rcu libandroid-glob.a glob.o
}
pkg_make_install() {
  install -Dm644 "$PKG_DIR/glob.h" "$STAGE$SCRATCH_PREFIX/include/glob.h"
  install -Dm755 libandroid-glob.so "$STAGE$SCRATCH_PREFIX/lib/libandroid-glob.so"
  install -Dm644 libandroid-glob.a "$STAGE$SCRATCH_PREFIX/lib/libandroid-glob.a"
  install -Dm644 "$PKG_DIR/LICENSE" "$STAGE$SCRATCH_PREFIX/share/doc/libandroid-glob/LICENSE"
}
