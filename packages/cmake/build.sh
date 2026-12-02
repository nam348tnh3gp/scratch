# CMake 4.5.1 — cross-compile bằng cmake của máy build với toolchain file của NDK (đích = Android, như Termux), dùng các
# thư viện đi kèm nguồn cmake (libarchive, curl, zlib, expat, jsoncpp, rhash...) thay vì tách gói; cần openssl
# (file(DOWNLOAD https)) và libiconv (libarchive). libc++ liên kết tĩnh. Không có ccmake. Dùng đủ 5 patch Termux
# (Android-GNU, Clang.cmake gold, CPackLib AppImage, /bin/sh -> prefix x2).
# libuv: dùng gói libuv (CMAKE_USE_SYSTEM_LIBUV) vì bản đi kèm cần posix_spawn*/pthread_setaffinity_np mà NDK API 24 không
# khai báo. Shim -I: android_lf.h rỗng (libarchive đi kèm) và langinfo.h (nl_langinfo). Không truyền -D_GNU_SOURCE: zstd đi kèm khi thấy macro này sẽ gọi qsort_r (bionic chỉ khai báo từ API 36).
PKG_HOMEPAGE=https://cmake.org/
PKG_DESCRIPTION="Bộ công cụ build, test và đóng gói CMake"
PKG_LICENSE="BSD-3-Clause"
PKG_VERSION=4.5.1
PKG_REVISION=0
PKG_SRCURL="https://www.cmake.org/files/v${PKG_VERSION%.*}/cmake-$PKG_VERSION.tar.gz"
PKG_SHA256=a79bf33cbe05686fdf79c2bbbcfe5e8e62ad16d3d540fa737cbedfeed41fb69e
PKG_DEPENDS="libiconv, libuv, openssl, ca-certificates"
PKG_BUILD_IN_SRC=0

pkg_configure() {
  command -v cmake >/dev/null || die "cmake: cần cmake trên máy build"
  local ndk="${ANDROID_NDK_HOME:-${ANDROID_NDK_ROOT:-}}" abi
  [ -f "$ndk/build/cmake/android.toolchain.cmake" ] || die "cmake: thiếu toolchain file của NDK"
  case "$ARCH" in
    aarch64) abi=arm64-v8a ;; arm) abi=armeabi-v7a ;; i686) abi=x86 ;; x86_64) abi=x86_64 ;;
    *) die "cmake: kiến trúc không hỗ trợ: $ARCH" ;;
  esac
  # libarchive đi kèm cmake: archive.h include "android_lf.h" khi biên dịch cho Android, nhưng file này thuộc contrib/android
  # của libarchive và cmake không kèm theo. Từ API 21 bionic đã có off_t 64-bit nên header rỗng là đủ.
  mkdir -p "$BUILD_DIR/shim"
  printf '%s\n' '#ifndef ANDROID_LF_H' '#define ANDROID_LF_H' '/* trống: API >= 21 không cần vá large file */' '#endif' > "$BUILD_DIR/shim/android_lf.h"
  # nl_langinfo: bionic chỉ khai báo từ API 26 (cmCMakeHostSystemInformationCommand.cxx). Recipe này dùng toolchain file của NDK
  # (không đi qua sysroot đã vá), nên đưa langinfo.h của Termux (nl_langinfo inline, không cần thư viện) vào đường dẫn -I.
  local lh="${ROOT:-$PKG_DIR/../..}/ndk-patches/langinfo.h"
  [ -f "$lh" ] || die "cmake: thiếu $lh"
  cp "$lh" "$BUILD_DIR/shim/langinfo.h"
  env -u CC -u CXX -u AR -u RANLIB -u NM -u STRIP -u CFLAGS -u CXXFLAGS -u CPPFLAGS -u LDFLAGS \
  cmake -S "$SRC_DIR" -B "$BUILD_DIR" \
    -DCMAKE_TOOLCHAIN_FILE="$ndk/build/cmake/android.toolchain.cmake" \
    -DANDROID_ABI="$abi" -DANDROID_PLATFORM="android-$ANDROID_API" -DANDROID_STL=c++_static \
    -DCMAKE_C_FLAGS="-I$DEPROOT/include -I$BUILD_DIR/shim" -DCMAKE_CXX_FLAGS="-I$DEPROOT/include -I$BUILD_DIR/shim" \
    -DCMAKE_EXE_LINKER_FLAGS="-L$DEPROOT/lib -Wl,-rpath-link,$DEPROOT/lib -Wl,-z,max-page-size=16384" \
    -DCMAKE_SHARED_LINKER_FLAGS="-L$DEPROOT/lib -Wl,-rpath-link,$DEPROOT/lib -Wl,-z,max-page-size=16384" \
    -DCMAKE_USE_SYSTEM_LIBUV=ON \
    -DLibUV_INCLUDE_DIR="$DEPROOT/include" -DLibUV_LIBRARY="$DEPROOT/lib/libuv.so" \
    -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX="$SCRATCH_PREFIX" \
    -DCMAKE_FIND_ROOT_PATH="$DEPROOT" \
    -DOPENSSL_ROOT_DIR="$DEPROOT" -DCMAKE_USE_OPENSSL=ON \
    -DICONV_INCLUDE_DIR="$DEPROOT/include" -DICONV_LIBRARY="$DEPROOT/lib/libiconv.so" \
    -DIconv_INCLUDE_DIR="$DEPROOT/include" -DIconv_LIBRARY="$DEPROOT/lib/libiconv.so" \
    -DCMAKE_SKIP_INSTALL_RPATH=ON -DBUILD_TESTING=OFF -DBUILD_CursesDialog=OFF \
    -DCMAKE_DOC_DIR=share/doc/cmake -DCMAKE_MAN_DIR=share/man \
    || die "cmake: cấu hình thất bại"
}

pkg_make() { make -j"$JOBS"; }
pkg_make_install() { make install DESTDIR="$STAGE"; }

pkg_post_install() {   # cwd = $STAGE$SCRATCH_PREFIX
  rm -rf share/doc share/cmake-*/Help share/bash-completion share/emacs share/aclocal
}
