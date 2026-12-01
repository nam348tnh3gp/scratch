# ffmpeg 9.1 — nguồn/sha256 và configure.patch (SONAME có số phiên bản trên Android) theo Termux.
# Bản GỌN: chỉ codec/định dạng có sẵn trong FFmpeg + openssl (https) + zlib/bzip2/lzma. KHÔNG có libx264/x265/vpx/
# opus/lame/dav1d/freetype/... (mỗi cái là một gói riêng trong Termux). Giấy phép: LGPLv3 (--enable-version3, không --enable-gpl).
# Chưa build thử; máy build cần nasm cho x86/x86_64 (workflow đã cài).
PKG_HOMEPAGE=https://ffmpeg.org
PKG_DESCRIPTION="Công cụ và thư viện xử lý âm thanh/video (bản gọn, chưa có libx264/libvpx...)"
PKG_LICENSE="LGPL-3.0"
PKG_VERSION=9.1
PKG_REVISION=0
PKG_SRCURL="https://www.ffmpeg.org/releases/ffmpeg-${PKG_VERSION}.tar.xz"
PKG_SHA256=1a4d394ae63d190a526cd052eb4415c156b5c5e2df37efab41a7de0b8fde2433
PKG_DEPENDS="openssl, libbz2, liblzma, ca-certificates"

pkg_configure() {
  local farch extra=()
  case "$ARCH" in
    aarch64) farch=aarch64; extra=(--enable-neon) ;;
    arm)     farch=armeabi-v7a; extra=(--enable-neon); CFLAGS="$CFLAGS -Wno-error=incompatible-pointer-types" ;;
    i686)    farch=x86; extra=(--disable-asm) ;;     # tránh text relocation (ffmpeg ticket 4928), như Termux
    x86_64)  farch=x86_64 ;;
    *) die "ffmpeg: kiến trúc không hỗ trợ: $ARCH" ;;
  esac
  "$SRC_DIR/configure" \
    --arch="$farch" --target-os=android --enable-cross-compile \
    --cc="$CC" --cxx="$CXX" --as="$CC" --nm="$NM" --ar="$AR" --ranlib="$RANLIB" --strip="$STRIP" \
    --pkg-config=pkg-config \
    --extra-cflags="$CFLAGS $CPPFLAGS" --extra-ldflags="$LDFLAGS" \
    --prefix="$SCRATCH_PREFIX" \
    --enable-shared --disable-static --disable-symver --disable-doc --disable-ffplay \
    --disable-indevs --disable-outdevs --enable-indev=lavfi \
    --enable-version3 --enable-openssl --enable-zlib --enable-bzlib --enable-lzma \
    "${extra[@]}" \
    || die "ffmpeg: configure thất bại (xem ffbuild/config.log)"
}

pkg_post_install() {
  rm -f bin/ffplay
  rm -rf share/doc share/ffmpeg/examples share/man/man1/ffplay*
}
