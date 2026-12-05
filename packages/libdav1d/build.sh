# dav1d 1.5.5 theo Termux (meson cross). Cần meson + nasm trên máy build. i686 tắt asm (text relocation). Chưa build thử.
PKG_HOMEPAGE=https://code.videolan.org/videolan/dav1d/
PKG_DESCRIPTION="Bộ giải mã AV1 nhanh và chính xác"
PKG_LICENSE="BSD-2-Clause"
PKG_VERSION=1.5.5
PKG_REVISION=0
PKG_SRCURL="https://code.videolan.org/videolan/dav1d/-/archive/${PKG_VERSION}/dav1d-${PKG_VERSION}.tar.bz2"
PKG_SHA256=afc5378daba30eafd11d7b4f0ec863270d7b175f38393a2e1e0ff76f3a45c8b9
PKG_DEPENDS=""

pkg_configure() {
  command -v meson >/dev/null || die "dav1d: cần meson trên máy build"
  local fam cpu extra=()
  case "$ARCH" in
    aarch64) fam=aarch64 cpu=aarch64 ;; arm) fam=arm cpu=armv7 ;;
    i686) fam=x86 cpu=i686; extra=(-Denable_asm=false) ;; x86_64) fam=x86_64 cpu=x86_64 ;;
    *) die "dav1d: kiến trúc không hỗ trợ: $ARCH" ;;
  esac
  cat > "$BUILD_DIR/cross.txt" <<CF
[binaries]
c = '$CC'
cpp = '$CXX'
ar = '$AR'
strip = '$STRIP'
pkg-config = 'pkg-config'
[host_machine]
system = 'android'
cpu_family = '$fam'
cpu = '$cpu'
endian = 'little'
[built-in options]
c_args = ['-I$DEPROOT/include', '-fPIC']
c_link_args = ['-L$DEPROOT/lib', '-Wl,-rpath=$SCRATCH_PREFIX/lib', '-Wl,-z,max-page-size=16384']
CF
  meson setup "$BUILD_DIR/out" "$SRC_DIR" --cross-file "$BUILD_DIR/cross.txt" --prefix="$SCRATCH_PREFIX" --libdir=lib \
    --buildtype=release -Denable_tools=true -Denable_tests=false -Denable_examples=false "${extra[@]}" \
    || die "dav1d: meson thất bại"
}
pkg_make() { ninja -C "$BUILD_DIR/out" -j"$JOBS"; }
pkg_make_install() { DESTDIR="$STAGE" ninja -C "$BUILD_DIR/out" install; }
