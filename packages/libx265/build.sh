# x265 4.3 theo Termux (2 patch; @TERMUX_CLANG_TARGET_*@ thay bằng --target=<triple><API> khi vá). GPL-2.0.
# 64-bit: gộp 8/10/12-bit vào một thư viện (như Arch/Termux); 32-bit: chỉ 8-bit, tắt asm. Chưa build thử.
PKG_HOMEPAGE=https://www.x265.org/
PKG_DESCRIPTION="Bộ mã hoá video H.265/HEVC"
PKG_LICENSE="GPL-2.0"
PKG_VERSION=4.3
PKG_REVISION=0
PKG_SRCURL="https://github.com/Multicorewareinc/x265/releases/download/${PKG_VERSION}/x265_${PKG_VERSION}.tar.gz"
PKG_SHA256=83c53e4c8bbb8f1e33ed59e10a7d621d1d7801ca853910c3eb41f038b8ffb121
PKG_DEPENDS="libandroid-posix-semaphore"

pkg_patch() {
  local v; v=$(sed -En 's/^.*set\(X265_BUILD ([0-9]+).*$/\1/p' source/CMakeLists.txt)
  [ "$v" = 217 ] || die "x265: SOVERSION $v != 217 (xem lại các gói phụ thuộc)"
  # Như Termux: lệnh biên dịch file .S gọi thẳng compiler (không qua toolchain cmake) nên phải tự mang --target.
  sed_checked source/CMakeLists.txt -e "s|@SCRATCH_CLANG_TARGET@|--target=${CLANG_TRIPLE}${ANDROID_API}|"
  # dynamicHDR10 (ENABLE_HDR10_PLUS) có khối ARM riêng với -mcpu=native -mfloat-abi=hard mà clang Android không nhận (patch Termux không đụng tới):
  # đổi sang cờ như khối đã vá trong source/CMakeLists.txt (ARMv7 NEON softfp).
  sed_checked source/dynamicHDR10/CMakeLists.txt \
    -e "s|-mcpu=native -mfloat-abi=hard -mfpu=neon -marm -fPIC|--target=${CLANG_TRIPLE}${ANDROID_API} -march=armv7-a -mfpu=neon -mfloat-abi=softfp -mthumb -fPIC|" \
    -e "s|-mcpu=native -mfloat-abi=hard -mfpu=vfp -marm|--target=${CLANG_TRIPLE}${ANDROID_API} -march=armv7-a -mfpu=neon -mfloat-abi=softfp -mthumb -fPIC|"
}

_x265_cmake() {   # _x265_cmake <thư-mục-build> [đối số...]
  # bionic không có libpthread (đã nằm trong libc) mà x265 CLI vẫn đòi -lpthread: đặt libpthread.a rỗng vào đường tìm thư viện.
  mkdir -p "$SRC_DIR/../stub-lib"; [ -f "$SRC_DIR/../stub-lib/libpthread.a" ] || "$AR" rc "$SRC_DIR/../stub-lib/libpthread.a"
  local CMAKE_EXTRA_LDFLAGS="-landroid-posix-semaphore -L$(cd "$SRC_DIR/../stub-lib" && pwd)"; export CMAKE_EXTRA_LDFLAGS
  local d="$1"; shift
  mkdir -p "$d"; local saved="$BUILD_DIR"; BUILD_DIR="$d"
  cmake_android "$SRC_DIR/source" -DENABLE_HDR10_PLUS=ON \
    "$@"
  BUILD_DIR="$saved"
}

pkg_configure() {
  case "$ARCH" in
    arm|i686) _x265_cmake "$BUILD_DIR" -DENABLE_ASSEMBLY=OFF -DENABLE_SHARED=ON; return ;;
  esac
  _x265_cmake "$BUILD_DIR/10bit" -DENABLE_CLI=OFF -DENABLE_SHARED=OFF -DEXPORT_C_API=OFF -DHIGH_BIT_DEPTH=ON
  _x265_cmake "$BUILD_DIR/12bit" -DENABLE_CLI=OFF -DENABLE_SHARED=OFF -DEXPORT_C_API=OFF -DHIGH_BIT_DEPTH=ON -DMAIN12=ON
  _x265_cmake "$BUILD_DIR" -DENABLE_SHARED=ON -DEXTRA_LIB='x265_main10.a;x265_main12.a' \
    -DEXTRA_LINK_FLAGS="-L$BUILD_DIR" -DLINKED_10BIT=ON -DLINKED_12BIT=ON
}
pkg_make() {
  case "$ARCH" in arm|i686) make -j"$JOBS"; return ;; esac
  make -C "$BUILD_DIR/10bit" -j"$JOBS"
  make -C "$BUILD_DIR/12bit" -j"$JOBS"
  ln -sf "$BUILD_DIR/10bit/libx265.a" "$BUILD_DIR/libx265_main10.a"
  ln -sf "$BUILD_DIR/12bit/libx265.a" "$BUILD_DIR/libx265_main12.a"
  make -j"$JOBS"
}
