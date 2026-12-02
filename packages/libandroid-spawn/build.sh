# posix_spawn cho Android API < 28 (bionic chỉ khai báo/cung cấp từ API 28). Mã nguồn lấy từ Termux (BSD-2-Clause).
# libuv (và cmake) dùng posix_spawn nên cần header spawn.h + libandroid-spawn. Chưa build thử.
PKG_HOMEPAGE=https://man7.org/linux/man-pages/man3/posix_spawn.3.html
PKG_DESCRIPTION="Thư viện posix_spawn cho Android"
PKG_LICENSE="BSD-2-Clause"
PKG_VERSION=0.3
PKG_REVISION=0
PKG_NO_SOURCE=1
PKG_DEPENDS="libc++"

pkg_configure() { :; }
pkg_make() {
  $CXX $CFLAGS $CPPFLAGS -I"$PKG_DIR" -fPIC -c "$PKG_DIR/posix_spawn.cpp" -o posix_spawn.o
  $CXX $LDFLAGS -shared posix_spawn.o -o libandroid-spawn.so
  $AR rcu libandroid-spawn.a posix_spawn.o
}
pkg_make_install() {
  install -Dm644 "$PKG_DIR/posix_spawn.h" "$STAGE$SCRATCH_PREFIX/include/spawn.h"
  install -Dm755 libandroid-spawn.so "$STAGE$SCRATCH_PREFIX/lib/libandroid-spawn.so"
  install -Dm644 libandroid-spawn.a "$STAGE$SCRATCH_PREFIX/lib/libandroid-spawn.a"
  install -Dm644 "$PKG_DIR/LICENSE" "$STAGE$SCRATCH_PREFIX/share/doc/libandroid-spawn/LICENSE"
}
