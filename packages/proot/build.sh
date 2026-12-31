# proot 5.1.107.107 (bản fork của Termux) — giả lập chroot/bind mount/binfmt_misc không cần root. Theo công thức Termux.
# Loader cài ở libexec/proot thay vì giải nén mỗi lần chạy. Chưa build thử với NDK thật.
PKG_HOMEPAGE=https://proot-me.github.io/
PKG_DESCRIPTION="Giả lập chroot, bind mount và binfmt_misc cho người dùng thường"
PKG_LICENSE="GPL-2.0"
PKG_VERSION=5.1.107.107
PKG_REVISION=0
# Termux dùng bản .zip (sha a5281b98…, đã đối chiếu: trùng); pack chỉ giải nén tar nên dùng bản .tar.gz của cùng tag.
PKG_SRCURL="https://github.com/termux/proot/archive/v$PKG_VERSION.tar.gz"
PKG_SHA256=ed0dbddc810ec2fab480c0f31b93aeba1623b7e7965a493245477bba9cec5696
PKG_DEPENDS="libandroid-shmem, libtalloc"
PKG_BUILD_IN_SRC=1

# Đường dẫn loader được ghi cứng vào binary (đường dẫn trên điện thoại); Makefile của proot cài loader tới đúng đường dẫn này
# mà không có DESTDIR nên pkg_make_install cài tay vào $STAGE.
export PROOT_UNBUNDLE_LOADER="$SCRATCH_PREFIX/libexec/proot"
CPPFLAGS="$CPPFLAGS -DARG_MAX=131072 -DVERSION=\\\"$PKG_VERSION\\\""
export CPPFLAGS

pkg_configure() { :; }
pkg_make() { make -C src -j"$JOBS" PROOT_WITH_LIBANDROID_SHMEM=true; }
pkg_make_install() {
  local p="$STAGE$SCRATCH_PREFIX"
  install -Dm755 src/proot "$p/bin/proot"
  install -Dm755 src/loader/loader "$p/libexec/proot/loader"
  if [ -f src/loader/loader-m32 ]; then install -Dm755 src/loader/loader-m32 "$p/libexec/proot/loader32"; fi
}
pkg_post_install() {   # cwd = $STAGE$SCRATCH_PREFIX
  install -Dm644 "$SRC_DIR/doc/proot/man.1" share/man/man1/proot.1
  subst < "$PKG_DIR/scratch-chroot" > bin/scratch-chroot
  chmod 755 bin/scratch-chroot
}
