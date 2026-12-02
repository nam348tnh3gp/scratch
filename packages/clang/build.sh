# clang + lld + llvm tools 21.1.8 chạy TRÊN máy Android, cross-build bằng toolchain NDK (CMake + Ninja).
# Theo công thức libllvm của Termux, rút gọn: chỉ projects clang;lld; backend AArch64/ARM/X86; không lldb/mlir/openmp/
# polly/flang/compiler-rt (libclang_rt.builtins lấy sẵn từ NDK); tắt zlib/zstd/xml/ffi/terminfo để bớt gói phụ thuộc.
# Tốn RAM/đĩa/thời gian (vài giờ mỗi kiến trúc): workflow bật zram + dọn đĩa khi dựng gói này. Chưa build thử.
# Dùng patch của Termux cho phần được build (clang/llvm/lld): Options.td (-ftermux-rpath), driver Linux/Gnu/ToolChain
# (-lc++_shared, đường dẫn thư viện Android, không gọi gcc, -lm), SanitizerArgs, Path.inc, rtdyld, SmallVector,
# ItaniumDemangle, lld AArch64. Bỏ các patch của lldb/mlir/openmp/compiler-rt vì không build các thành phần đó.
# clang-lib-Driver-ToolChain.cpp.patch: đã thêm 2 dòng header ---/+++ bị thiếu trong bản gốc của Termux.
PKG_HOMEPAGE=https://clang.llvm.org/
PKG_DESCRIPTION="Trình biên dịch C/C++ clang, trình liên kết lld và các công cụ LLVM"
PKG_LICENSE="Apache-2.0 WITH LLVM-exception"
PKG_VERSION=21.1.8
PKG_REVISION=0
PKG_SRCURL="https://github.com/llvm/llvm-project/releases/download/llvmorg-$PKG_VERSION/llvm-project-$PKG_VERSION.src.tar.xz"
PKG_SHA256=4633a23617fa31a3ea51242586ea7fb1da7140e426bd62fc164261fe036aa142
PKG_DEPENDS="libc++, ndk-sysroot"
PKG_BUILD_IN_SRC=0

pkg_configure() {
  command -v cmake >/dev/null && command -v ninja >/dev/null || die "clang: cần cmake và ninja trên máy build"
  local ndk="${ANDROID_NDK_HOME:-${ANDROID_NDK_ROOT:-}}" abi triple host="$WORK/host"
  [ -f "$ndk/build/cmake/android.toolchain.cmake" ] || die "clang: thiếu toolchain file của NDK"
  case "$ARCH" in
    aarch64) abi=arm64-v8a;   triple="aarch64-unknown-linux-android$ANDROID_API"; _tarch=AArch64 ;;
    arm)     abi=armeabi-v7a; triple="armv7a-unknown-linux-androideabi$ANDROID_API"; _tarch=ARM ;;
    i686)    abi=x86;         triple="i686-unknown-linux-android$ANDROID_API"; _tarch=X86 ;;
    x86_64)  abi=x86_64;      triple="x86_64-unknown-linux-android$ANDROID_API"; _tarch=X86 ;;
    *) die "clang: kiến trúc không hỗ trợ: $ARCH" ;;
  esac

  # 1) công cụ tblgen chạy trên máy build
  log "clang: dựng tblgen cho máy build"
  env -u CC -u CXX -u CFLAGS -u CXXFLAGS -u CPPFLAGS -u LDFLAGS cmake -G Ninja -S "$SRC_DIR/llvm" -B "$host" \
    -DCMAKE_BUILD_TYPE=Release -DCMAKE_C_COMPILER=gcc -DCMAKE_CXX_COMPILER=g++ \
    -DLLVM_ENABLE_PROJECTS='clang;lld' -DLLVM_TARGETS_TO_BUILD=X86 \
    -DLLVM_INCLUDE_TESTS=OFF -DLLVM_INCLUDE_BENCHMARKS=OFF -DLLVM_INCLUDE_EXAMPLES=OFF -DLLVM_INCLUDE_DOCS=OFF \
    || die "clang: cấu hình host thất bại"
  env -u CC -u CXX -u CFLAGS -u CXXFLAGS -u CPPFLAGS -u LDFLAGS ninja -C "$host" -j"$JOBS" \
    llvm-tblgen llvm-min-tblgen clang-tblgen || die "clang: dựng tblgen thất bại"

  # 2) cấu hình bản đích; sysroot mặc định = files/ (usr/include, usr/lib = $SCRATCH_PREFIX/{include,lib})
  log "clang: cấu hình $ARCH ($triple)"
  env -u CC -u CXX -u AR -u RANLIB -u NM -u STRIP -u CFLAGS -u CXXFLAGS -u CPPFLAGS -u LDFLAGS \
  cmake -G Ninja -S "$SRC_DIR/llvm" -B "$BUILD_DIR" \
    -DCMAKE_TOOLCHAIN_FILE="$ndk/build/cmake/android.toolchain.cmake" \
    -DANDROID_ABI="$abi" -DANDROID_PLATFORM="android-$ANDROID_API" -DANDROID_STL=c++_shared \
    -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX="$SCRATCH_PREFIX" \
    -DCMAKE_EXE_LINKER_FLAGS="-Wl,-z,max-page-size=16384" -DCMAKE_SHARED_LINKER_FLAGS="-Wl,-z,max-page-size=16384" \
    -DLLVM_NATIVE_TOOL_DIR="$host/bin" -DCROSS_TOOLCHAIN_FLAGS_NATIVE= \
    -DLLVM_HOST_TRIPLE="$triple" -DLLVM_DEFAULT_TARGET_TRIPLE="$triple" -DLLVM_TARGET_ARCH="$_tarch" \
    -DLLVM_ENABLE_PROJECTS='clang;lld' -DLLVM_TARGETS_TO_BUILD='AArch64;ARM;X86' \
    -DLLVM_ENABLE_PIC=ON -DLLVM_ENABLE_RTTI=ON \
    -DLLVM_BUILD_LLVM_DYLIB=ON -DLLVM_LINK_LLVM_DYLIB=ON -DCLANG_LINK_CLANG_DYLIB=ON \
    -DLLVM_ENABLE_ZLIB=OFF -DLLVM_ENABLE_ZSTD=OFF -DLLVM_ENABLE_LIBXML2=OFF -DLLVM_ENABLE_FFI=OFF \
    -DLLVM_ENABLE_TERMINFO=OFF -DLLVM_ENABLE_LIBEDIT=OFF \
    -DCLANG_DEFAULT_CXX_STDLIB=libc++ -DCLANG_DEFAULT_LINKER=lld \
    -DCLANG_DEFAULT_RTLIB=compiler-rt -DCLANG_DEFAULT_UNWINDLIB=libunwind \
    -DDEFAULT_SYSROOT="$(dirname "$SCRATCH_PREFIX")" \
    -DCLANG_ENABLE_STATIC_ANALYZER=OFF -DCLANG_ENABLE_ARCMT=OFF \
    -DLLVM_INCLUDE_TESTS=OFF -DCLANG_INCLUDE_TESTS=OFF -DLLVM_INCLUDE_BENCHMARKS=OFF \
    -DLLVM_INCLUDE_EXAMPLES=OFF -DLLVM_INCLUDE_DOCS=OFF -DCLANG_INCLUDE_DOCS=OFF \
    -DLLVM_INSTALL_UTILS=ON -DLLVM_INSTALL_BINUTILS_SYMLINKS=ON \
    -DLLVM_PARALLEL_LINK_JOBS=2 \
    || die "clang: cấu hình thất bại"
}

pkg_make() { ninja -C "$BUILD_DIR" -j"$JOBS" || die "clang: ninja thất bại"; }

pkg_make_install() {
  DESTDIR="$STAGE" ninja -C "$BUILD_DIR" install || die "clang: ninja install thất bại"
}

pkg_post_install() {   # cwd = $STAGE$SCRATCH_PREFIX
  local ndk="${ANDROID_NDK_HOME:-${ANDROID_NDK_ROOT:-}}" major="${PKG_VERSION%%.*}" carch="$ARCH" rt t
  # bản dev của LLVM không cần trên máy
  rm -rf include lib/cmake share/man share/doc share/opt-viewer share/clang/bash-autocomplete.sh
  rm -f lib/*.a
  for t in clang cc c++ cpp gcc g++; do ln -sf "clang-$major" "bin/$t"; done
  ln -sf clang-$major bin/clang++
  ln -sf ld.lld bin/ld
  ln -sfn "$major" lib/clang/latest

  # Như Termux: tên có tiền tố triple là wrapper chọn đúng --target (kèm API) để configure/libtool nhận ra compiler
  local target="${CLANG_TRIPLE}${ANDROID_API}" w
  for t in clang clang++ cpp gcc g++; do
    w="bin/${HOST_TRIPLE}-$t"
    rm -f "$w"
    cat > "$w" <<WRAP
#!$SCRATCH_PREFIX/bin/bash
if [ "\$1" != "-cc1" ]; then
  "\$(dirname "\$0")/$t" --target=$target "\$@"
else
  "\$(dirname "\$0")/$t" "\$@"
fi
WRAP
    chmod 755 "$w"
  done
  for t in ar ld nm objdump ranlib readelf strip; do ln -sf "$t" "bin/${HOST_TRIPLE}-$t"; done

  # libclang_rt.builtins: lấy sẵn từ NDK (cùng ABI), đặt vào resource dir của clang vừa dựng
  rt=$(ls "$ndk"/toolchains/llvm/prebuilt/linux-x86_64/lib/clang/*/lib/linux/libclang_rt.builtins-"$carch"-android.a 2>/dev/null | head -n1)
  [ -n "$rt" ] || die "clang: không thấy libclang_rt.builtins-$carch-android.a trong NDK"
  mkdir -p "lib/clang/$major/lib/linux"
  cp -L "$rt" "lib/clang/$major/lib/linux/"
  [ -d "lib/clang/$major/include" ] || die "clang: thiếu lib/clang/$major/include (phiên bản resource dir khác?)"
}
