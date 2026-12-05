# backtrace(3)/backtrace_symbols(3)... cho Android API < 33 (mã lấy từ Bionic qua Termux). rustc liên kết -landroid-execinfo
# (patch 0005 của Termux khai báo backtrace() cho Android). Chưa build thử.
PKG_HOMEPAGE=https://man7.org/linux/man-pages/man3/backtrace.3.html
PKG_DESCRIPTION="Thư viện backtrace cho Android"
PKG_LICENSE="BSD-2-Clause"
PKG_VERSION=0.1
PKG_REVISION=3
PKG_NO_SOURCE=1
PKG_DEPENDS=""

pkg_configure() { :; }
pkg_make() {
  $CC $CFLAGS $CPPFLAGS -I"$PKG_DIR" -fPIC -c "$PKG_DIR/execinfo.c" -o execinfo.o
  $CC $LDFLAGS -shared execinfo.o -o libandroid-execinfo.so -Wl,-soname=libandroid-execinfo.so
  $AR rcu libandroid-execinfo.a execinfo.o
}
pkg_make_install() {
  install -Dm644 "$PKG_DIR/execinfo.h" "$STAGE$SCRATCH_PREFIX/include/execinfo.h"
  install -Dm644 libandroid-execinfo.a "$STAGE$SCRATCH_PREFIX/lib/libandroid-execinfo.a"
  install -Dm755 libandroid-execinfo.so "$STAGE$SCRATCH_PREFIX/lib/libandroid-execinfo.so"
  ln -sf libandroid-execinfo.so "$STAGE$SCRATCH_PREFIX/lib/libexecinfo.so"
  install -Dm644 "$PKG_DIR/LICENSE" "$STAGE$SCRATCH_PREFIX/share/doc/libandroid-execinfo/LICENSE"
}
