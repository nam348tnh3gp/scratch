# libvpx 1.17.0 theo Termux (2 patch: bỏ -static trên android, cho phép --enable-shared trên android). Chưa build thử.
PKG_HOMEPAGE=https://www.webmproject.org
PKG_DESCRIPTION="Codec VP8 và VP9"
PKG_LICENSE="BSD-3-Clause"
PKG_VERSION=1.17.0
PKG_REVISION=0
PKG_SRCURL="https://github.com/webmproject/libvpx/archive/refs/tags/v${PKG_VERSION}.tar.gz"
PKG_SHA256=1020f184046187baa2985dbde38e0691f49c44088bca7a1842b0236c6081dc0a
PKG_DEPENDS=""

pkg_configure() {
  local tgt
  case "$ARCH" in
    aarch64) tgt=(--force-target=arm64-v8a-android-gcc) ;;
    arm)     tgt=(--target=armv7-android-gcc --disable-neon-asm) ;;
    i686)    tgt=(--target=x86-android-gcc) ;;
    x86_64)  tgt=(--target=x86_64-android-gcc) ;;
    *) die "libvpx: kiến trúc không hỗ trợ: $ARCH" ;;
  esac
  export CC CXX AR NM STRIP LD="$CC" AS="${AS:-}"; unset AS
  "$SRC_DIR/configure" "${tgt[@]}" --prefix="$SCRATCH_PREFIX" \
    --disable-examples --disable-docs --disable-realtime-only --disable-unit-tests --enable-pic \
    --enable-postproc --enable-vp8 --enable-vp9 --enable-vp9-highbitdepth --enable-vp9-temporal-denoising \
    --enable-vp9-postproc --enable-shared --disable-static --enable-small --as=auto --extra-cflags="-fPIC" \
    || { tail -n 40 config.log >&2 2>/dev/null; die "libvpx: configure thất bại"; }
}
pkg_make() { make -j"$JOBS"; }
