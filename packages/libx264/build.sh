# x264 (commit 4613ac3c, 0.164.3191) theo Termux. GPL-2.0. x86/x86_64 tắt asm như Termux (tránh text relocation / nasm).
# Tắt lavf/swscale để không vòng phụ thuộc với ffmpeg. Chưa build thử.
PKG_HOMEPAGE=https://www.videolan.org/developers/x264.html
PKG_DESCRIPTION="Bộ mã hoá video H.264/MPEG-4 AVC"
PKG_LICENSE="GPL-2.0"
PKG_VERSION=0.164.3191
PKG_REVISION=0
_COMMIT=4613ac3c15fd75cebc4b9f65b7fb95e70a3acce1
PKG_SRCURL="https://code.videolan.org/videolan/x264/-/archive/$_COMMIT/x264-$_COMMIT.tar.bz2"
PKG_SHA256=2a1b197fd1fbc85045794f18c9353648a9ae3cbe194b7b92d523d096f9445464
PKG_DEPENDS=""

pkg_configure() {
  local extra=()
  case "$ARCH" in i686|x86_64) extra=(--disable-asm) ;; esac
  export CC AR RANLIB STRIP
  "$SRC_DIR/configure" --host="$HOST_TRIPLE" --prefix="$SCRATCH_PREFIX" \
    --enable-shared --enable-pic --disable-lavf --disable-swscale --disable-ffms --disable-opencl \
    --extra-cflags="$CFLAGS $CPPFLAGS" --extra-ldflags="$LDFLAGS" "${extra[@]}" \
    || { tail -n 40 config.log >&2 2>/dev/null; die "x264: configure thất bại"; }
}
pkg_make() { make -j"$JOBS"; }
pkg_make_install() { make install DESTDIR="$STAGE"; }
