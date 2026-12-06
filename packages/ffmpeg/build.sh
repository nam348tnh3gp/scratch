# ffmpeg 9.1 — nguồn/sha256 và configure.patch (SONAME có số phiên bản trên Android) theo Termux.
# Bản "tầng A": thêm các codec/thư viện độc lập (x264, x265, vpx, opus, lame, vorbis, theora, webp, dav1d, aom, svt-av1,
# AMR, xvid, soxr, vidstab, zimg, lcms2, libssh, srt, zmq, libxml2, gme). CHƯA bật tầng B (recipe libass/freetype/fontconfig/fribidi/harfbuzz/libbluray/libdvdnav/libdvdread đã có sẵn trong packages/,
# thêm vào PKG_DEPENDS + cờ --enable-lib* khi cần). CHƯA có librav1e/libjxl/libvmaf/libplacebo... Giấy phép: GPL-3.0 (--enable-gpl --enable-version3).
# Chưa build thử; máy build cần nasm (x86/x86_64) và meson (dav1d) — workflow đã cài.
PKG_HOMEPAGE=https://ffmpeg.org
PKG_DESCRIPTION="Công cụ và thư viện xử lý âm thanh/video (kèm x264, x265, vpx, opus, dav1d, aom...)"
PKG_LICENSE="GPL-3.0"
PKG_VERSION=9.1
PKG_REVISION=0
PKG_SRCURL="https://www.ffmpeg.org/releases/ffmpeg-${PKG_VERSION}.tar.xz"
PKG_SHA256=1a4d394ae63d190a526cd052eb4415c156b5c5e2df37efab41a7de0b8fde2433
PKG_DEPENDS="openssl, libbz2, liblzma, ca-certificates, libogg, libvorbis, libtheora, libopus, libmp3lame, libvpx, libx264, libx265, libwebp, libdav1d, libaom, svt-av1, libopencore-amr, libvo-amrwbenc, xvidcore, libsoxr, libvidstab, libzimg, littlecms, libssh, libsrt, libzmq, libxml2, game-music-emu"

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
    --enable-gpl --enable-version3 --enable-openssl \
    --enable-libx264 --enable-libx265 --enable-libvpx --enable-libopus --enable-libmp3lame --enable-libvorbis \
    --enable-libtheora --enable-libwebp --enable-libdav1d --enable-libaom --enable-libsvtav1 \
    --enable-libopencore-amrnb --enable-libopencore-amrwb --enable-libvo-amrwbenc --enable-libxvid \
    --enable-libsoxr --enable-libvidstab --enable-libzimg --enable-lcms2 --enable-libssh --enable-libsrt \
    --enable-libzmq --enable-libxml2 --enable-libgme --enable-zlib --enable-bzlib --enable-lzma \
    "${extra[@]}" \
    || die "ffmpeg: configure thất bại (xem ffbuild/config.log)"
}

pkg_post_install() {
  rm -f bin/ffplay
  rm -rf share/doc share/ffmpeg/examples share/man/man1/ffplay*
}
