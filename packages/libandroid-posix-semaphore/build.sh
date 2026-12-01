# Thư viện sem_open/sem_unlink cho Android (bionic trả lỗi) — mã nguồn semaphore.c lấy từ Termux (MIT).
# Python (multiprocessing) liên kết với -landroid-posix-semaphore. Chưa build thử.
PKG_HOMEPAGE=https://man7.org/linux/man-pages/man7/sem_overview.7.html
PKG_DESCRIPTION="Thư viện semaphore POSIX có tên cho Android"
PKG_LICENSE="MIT"
PKG_VERSION=0.1
PKG_REVISION=4
PKG_NO_SOURCE=1
PKG_DEPENDS=""

pkg_configure() { :; }
pkg_make() {
  $CC $CFLAGS $CPPFLAGS -c "$PKG_DIR/semaphore.c" -o semaphore.o
  $CC $LDFLAGS -shared semaphore.o -o libandroid-posix-semaphore.so
  $AR rcu libandroid-posix-semaphore.a semaphore.o
}
pkg_make_install() {
  install -Dm755 libandroid-posix-semaphore.so "$STAGE$SCRATCH_PREFIX/lib/libandroid-posix-semaphore.so"
  install -Dm644 libandroid-posix-semaphore.a "$STAGE$SCRATCH_PREFIX/lib/libandroid-posix-semaphore.a"
  install -Dm644 "$PKG_DIR/LICENSE" "$STAGE$SCRATCH_PREFIX/share/doc/libandroid-posix-semaphore/LICENSE"
}
