# libandroid-shmem 0.7 — System V shared memory trên Android qua ashmem (proot dùng). Theo công thức Termux.
# Header cài vào include/sys/shm.h (đè sys/shm.h của NDK nhờ -I prefix). Chưa build thử với NDK thật.
PKG_HOMEPAGE=https://github.com/termux/libandroid-shmem
PKG_DESCRIPTION="Giả lập System V shared memory trên Android bằng ashmem"
PKG_LICENSE="BSD-3-Clause"
PKG_VERSION=0.7
PKG_REVISION=0
PKG_SRCURL="https://github.com/termux/libandroid-shmem/archive/refs/tags/v$PKG_VERSION.tar.gz"
PKG_SHA256=1e5ff8459bc0a8c229dd8a94b27d119987e09ef3414331c2b5ebfff20b98e867
PKG_DEPENDS=""
PKG_BUILD_IN_SRC=1

pkg_configure() { :; }
pkg_make() { make -j"$JOBS" libandroid-shmem.a libandroid-shmem.so; }
pkg_make_install() { make install PREFIX="$SCRATCH_PREFIX" DESTDIR="$STAGE"; }
