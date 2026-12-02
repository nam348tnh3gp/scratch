# CMake 4.5.1 — cross-compile bằng cmake của máy build (cần `cmake` + make trên host), dùng các thư viện đi kèm
# nguồn (libarchive, curl, zlib, expat, jsoncpp, libuv, rhash...) thay vì tách gói như Termux; chỉ cần openssl cho
# file(DOWNLOAD https). Không có ccmake. Đường dẫn /bin/sh sửa sang prefix như Termux; hai patch Android-GNU/Clang.cmake
# của Termux không cần vì đây coi đích là Linux. Chưa build thử: cross-compile cmake hay vướng try_run.
PKG_HOMEPAGE=https://cmake.org/
PKG_DESCRIPTION="Bộ công cụ build, test và đóng gói CMake"
PKG_LICENSE="BSD-3-Clause"
PKG_VERSION=4.5.1
PKG_REVISION=0
PKG_SRCURL="https://www.cmake.org/files/v${PKG_VERSION%.*}/cmake-$PKG_VERSION.tar.gz"
PKG_SHA256=a79bf33cbe05686fdf79c2bbbcfe5e8e62ad16d3d540fa737cbedfeed41fb69e
PKG_DEPENDS="libiconv, openssl, ca-certificates"
PKG_BUILD_IN_SRC=0

# libc++ liên kết tĩnh: máy đích không có libc++_shared.so trong prefix.
LDFLAGS="$LDFLAGS -static-libstdc++"
export LDFLAGS

pkg_patch() {
  sed_checked Source/cmExecProgramCommand.cxx -e "s|{ \"/bin/sh\", \"-c\"|{ \"$SCRATCH_PREFIX/bin/sh\", \"-c\"|"
  sed_checked Source/cmLocalUnixMakefileGenerator3.cxx -e "s|\"SHELL = /bin/sh\\\\n\"|\"SHELL = $SCRATCH_PREFIX/bin/sh\\\\n\"|"
}

pkg_configure() {
  command -v cmake >/dev/null || die "cmake: cần cmake trên máy build"
  local proc="$ARCH"; [ "$ARCH" = arm ] && proc=armv7-a
  [ "$ARCH" = i686 ] && proc=i686
  cmake -S "$SRC_DIR" -B "$BUILD_DIR" \
    -DCMAKE_SYSTEM_NAME=Linux -DCMAKE_SYSTEM_PROCESSOR="$proc" -DCMAKE_CROSSCOMPILING=ON \
    -DCMAKE_C_COMPILER="$CC" -DCMAKE_CXX_COMPILER="$CXX" \
    -DCMAKE_AR="$AR" -DCMAKE_RANLIB="$RANLIB" -DCMAKE_STRIP="$STRIP" \
    -DCMAKE_C_FLAGS="$CFLAGS $CPPFLAGS" -DCMAKE_CXX_FLAGS="$CXXFLAGS $CPPFLAGS" \
    -DCMAKE_EXE_LINKER_FLAGS="$LDFLAGS" -DCMAKE_SHARED_LINKER_FLAGS="$LDFLAGS" \
    -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX="$SCRATCH_PREFIX" \
    -DCMAKE_FIND_ROOT_PATH="$DEPROOT" \
    -DCMAKE_FIND_ROOT_PATH_MODE_PROGRAM=NEVER -DCMAKE_FIND_ROOT_PATH_MODE_INCLUDE=ONLY \
    -DCMAKE_FIND_ROOT_PATH_MODE_LIBRARY=ONLY -DCMAKE_FIND_ROOT_PATH_MODE_PACKAGE=ONLY \
    -DOPENSSL_ROOT_DIR="$DEPROOT" -DCMAKE_USE_OPENSSL=ON \
    -DICONV_INCLUDE_DIR="$DEPROOT/include" -DICONV_LIBRARY="$DEPROOT/lib/libiconv.so" \
    -DIconv_INCLUDE_DIR="$DEPROOT/include" -DIconv_LIBRARY="$DEPROOT/lib/libiconv.so" \
    -DCMAKE_SKIP_INSTALL_RPATH=ON -DBUILD_TESTING=OFF -DBUILD_CursesDialog=OFF \
    -DCMAKE_DOC_DIR=share/doc/cmake -DCMAKE_MAN_DIR=share/man \
    -DKWSYS_LFS_WORKS=1 -DKWSYS_LFS_WORKS__TRYRUN_OUTPUT= \
    || die "cmake: cấu hình thất bại"
}

pkg_make() { make -j"$JOBS"; }
pkg_make_install() { make install DESTDIR="$STAGE"; }

pkg_post_install() {   # cwd = $STAGE$SCRATCH_PREFIX
  rm -rf share/doc share/cmake-*/Help share/bash-completion share/emacs share/aclocal
}
