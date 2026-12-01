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
  # Termux sửa sẵn sysroot NDK (paths.h có _PATH_TMP của Termux; semaphore.h đổi tên sem_open -> libandroid_sem_open).
  # Ở đây NDK nguyên bản nên truyền bằng macro tại dòng lệnh.
  local defs=(-D_PATH_TMP="\"$SCRATCH_PREFIX/tmp/\"" -Dsem_open=libandroid_sem_open
              -Dsem_close=libandroid_sem_close -Dsem_unlink=libandroid_sem_unlink)
  $CC $CFLAGS $CPPFLAGS "${defs[@]}" -fPIC -c "$PKG_DIR/semaphore.c" -o semaphore.o
  $CC $LDFLAGS -shared semaphore.o -o libandroid-posix-semaphore.so
  $AR rcu libandroid-posix-semaphore.a semaphore.o
}
pkg_make_install() {
  install -Dm755 libandroid-posix-semaphore.so "$STAGE$SCRATCH_PREFIX/lib/libandroid-posix-semaphore.so"
  install -Dm644 libandroid-posix-semaphore.a "$STAGE$SCRATCH_PREFIX/lib/libandroid-posix-semaphore.a"
  install -Dm644 "$PKG_DIR/LICENSE" "$STAGE$SCRATCH_PREFIX/share/doc/libandroid-posix-semaphore/LICENSE"
}
