# libandroid-support — theo công thức Termux. Bổ sung cho bionic các hàm multibyte/locale/math (mblen, wcwidth...)
# mà ndk-patches của Termux đã bỏ guard API 26. Gói khai báo phụ thuộc libandroid-support sẽ được link tường minh
# (-Wl,--no-as-needed,-landroid-support) trong scratch-build.sh. Chưa build thử với NDK thật.
PKG_HOMEPAGE=https://github.com/termux/libandroid-support
PKG_DESCRIPTION="Bổ sung multibyte, locale và math cho Android libc (bionic)"
PKG_LICENSE="Apache-2.0, MIT"
_LAS=29
_WCW=4
PKG_VERSION="$_LAS"
PKG_REVISION=1
PKG_SRCURL="https://github.com/termux/libandroid-support/archive/refs/tags/v$_LAS.tar.gz"
PKG_SHA256=8f74ce0f9cf70ec29f548696c248cac0ba560a2d8916a0fe1cf9316d5f167a80
PKG_DEPENDS=""
PKG_BUILD_IN_SRC=1

pkg_fetch_extra() {
  fetch_verified "https://github.com/termux/wcwidth/archive/refs/tags/v$_WCW.tar.gz" "wcwidth-$_WCW.tar.gz" \
    08489e00f797ffb3b71f9c1894c83e5ebe12c90a2ee0e1f9dc7c6eb29a2ff1a8
  _WCW_ARCHIVE="$FETCHED"
}

pkg_patch() {   # cwd = SRC_DIR
  mkdir -p "$WORK/wcwidth"
  tar -xf "$_WCW_ARCHIVE" -C "$WORK/wcwidth" --strip-components=1
  cp "$WORK/wcwidth/wcwidth.c" src/
}

pkg_configure() { :; }

pkg_make() {
  local c
  mkdir -p objects
  for c in $(find src -type f -iname '*.c'); do
    $CC $CPPFLAGS $CFLAGS -std=c99 -DNULL=0 -fPIC -Iinclude -c "$c" -o "objects/$(basename "$c").o"
  done
  ( cd objects
    $AR rcu ../libandroid-support.a ./*.o
    $CC $LDFLAGS -shared -o ../libandroid-support.so ./*.o )
}

pkg_make_install() {
  install -Dm600 libandroid-support.a "$STAGE$SCRATCH_PREFIX/lib/libandroid-support.a"
  install -Dm600 libandroid-support.so "$STAGE$SCRATCH_PREFIX/lib/libandroid-support.so"
}
