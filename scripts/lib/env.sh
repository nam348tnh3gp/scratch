# shellcheck shell=bash
# Prefix cứng + toolchain NDK cho từng kiến trúc. Không dùng gì của termux-packages.

SCRATCH_APP_PACKAGE="${SCRATCH_APP_PACKAGE:-com.tgfn.scratch}"
SCRATCH_PREFIX="/data/data/${SCRATCH_APP_PACKAGE}/files/usr"
ANDROID_API="${ANDROID_API:-24}"
export SCRATCH_APP_PACKAGE SCRATCH_PREFIX ANDROID_API

# setup_arch aarch64|arm|i686|x86_64|host   ("host" chỉ để tự kiểm tra pipeline bằng gcc)
setup_arch() {
  ARCH="$1"
  unset CC CXX AR RANLIB NM STRIP OBJCOPY OBJDUMP READELF LD CFLAGS CXXFLAGS CPPFLAGS LDFLAGS
  case "$ARCH" in
    aarch64) HOST_TRIPLE=aarch64-linux-android; CLANG_TRIPLE=aarch64-linux-android ;;
    arm)     HOST_TRIPLE=arm-linux-androideabi; CLANG_TRIPLE=armv7a-linux-androideabi ;;
    i686)    HOST_TRIPLE=i686-linux-android;    CLANG_TRIPLE=i686-linux-android ;;
    x86_64)  HOST_TRIPLE=x86_64-linux-android;  CLANG_TRIPLE=x86_64-linux-android ;;
    host)    HOST_TRIPLE=;                      CLANG_TRIPLE= ;;
    *) die "kiến trúc không hỗ trợ: $ARCH (aarch64|arm|i686|x86_64|host)" ;;
  esac

  DEPROOT="$DEPS_DIR/$ARCH$SCRATCH_PREFIX"   # nơi chứa include/lib của các gói phụ thuộc
  mkdir -p "$DEPROOT"

  if [ "$ARCH" = host ]; then
    CC=gcc CXX=g++ AR=ar RANLIB=ranlib NM=nm STRIP=strip OBJCOPY=objcopy OBJDUMP=objdump READELF=readelf LD=ld
  else
    local ndk="${ANDROID_NDK_HOME:-${ANDROID_NDK_ROOT:-}}"
    [ -n "$ndk" ] && [ -d "$ndk" ] || die "đặt ANDROID_NDK_HOME trỏ tới NDK (khuyên dùng r26d)"
    local tc="$ndk/toolchains/llvm/prebuilt/linux-x86_64/bin"
    [ -x "$tc/${CLANG_TRIPLE}${ANDROID_API}-clang" ] || die "không thấy clang NDK: $tc/${CLANG_TRIPLE}${ANDROID_API}-clang"
    CC="$tc/${CLANG_TRIPLE}${ANDROID_API}-clang"
    CXX="$tc/${CLANG_TRIPLE}${ANDROID_API}-clang++"
    AR="$tc/llvm-ar" RANLIB="$tc/llvm-ranlib" NM="$tc/llvm-nm" STRIP="$tc/llvm-strip"
    OBJCOPY="$tc/llvm-objcopy" OBJDUMP="$tc/llvm-objdump" READELF="$tc/llvm-readelf" LD="$tc/ld.lld"
  fi

  CPPFLAGS="-I$DEPROOT/include"
  CFLAGS="-Os -fPIC"
  CXXFLAGS="$CFLAGS"
  # rpath cứng về prefix -> không cần LD_LIBRARY_PATH hay patchelf; page 16 KB cho Android mới.
  LDFLAGS="-L$DEPROOT/lib"
  if [ "$ARCH" != host ]; then
    # Android NDK lld không cần --enable-new-dtags (GNU ld option).
    # Giữ RUNPATH để tìm thư viện trong prefix và căn trang 16 KB.
    LDFLAGS="$LDFLAGS -Wl,-rpath=$SCRATCH_PREFIX/lib -Wl,-z,max-page-size=16384"
  fi
  PKG_CONFIG_LIBDIR="$DEPROOT/lib/pkgconfig:$DEPROOT/share/pkgconfig"
  PKG_CONFIG_SYSROOT_DIR="$DEPS_DIR/$ARCH"

  # Rust (git >= 2.5x dựng libgitcore.a bằng cargo): tên target của rustc, linker/cc/ar là toolchain NDK.
  # Không export CARGO_BUILD_TARGET ở đây (chỉ gói dùng Rust mới đặt, xem packages/git/build.sh).
  case "$ARCH" in
    aarch64) RUST_TARGET=aarch64-linux-android ;;
    arm)     RUST_TARGET=armv7-linux-androideabi ;;
    i686)    RUST_TARGET=i686-linux-android ;;
    x86_64)  RUST_TARGET=x86_64-linux-android ;;
    *)       RUST_TARGET= ;;
  esac
  if [ -n "$RUST_TARGET" ]; then
    local _up="${RUST_TARGET//-/_}"
    _up="${_up^^}"
    export "CARGO_TARGET_${_up}_LINKER=$CC"
    export "CC_${RUST_TARGET//-/_}=$CC" "AR_${RUST_TARGET//-/_}=$AR"
  fi
  export ARCH HOST_TRIPLE CLANG_TRIPLE RUST_TARGET DEPROOT CC CXX AR RANLIB NM STRIP OBJCOPY OBJDUMP READELF LD \
         CPPFLAGS CFLAGS CXXFLAGS LDFLAGS PKG_CONFIG_LIBDIR PKG_CONFIG_SYSROOT_DIR
}
