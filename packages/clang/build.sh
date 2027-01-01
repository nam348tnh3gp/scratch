# clang + lld + llvm tools 21.1.8 chạy TRÊN máy Android, cross-build bằng toolchain NDK (CMake + Ninja).
# Theo công thức libllvm của Termux, rút gọn: chỉ projects clang;lld; backend AArch64/ARM/X86; không lldb/mlir/openmp/
# polly/flang/compiler-rt (libclang_rt.builtins lấy sẵn từ NDK); tắt zlib/zstd/xml/ffi/terminfo để bớt gói phụ thuộc.
# Tốn RAM/đĩa/thời gian (vài giờ mỗi kiến trúc): workflow bật zram + dọn đĩa khi dựng gói này.
# Dùng ĐỦ patch của libllvm (Termux): phần được build (clang/llvm/lld) có tác dụng; compiler-rt/lldb/mlir/openmp chưa build nhưng patch vẫn áp để khớp Termux.
PKG_HOMEPAGE=https://clang.llvm.org/
PKG_DESCRIPTION="Trình biên dịch C/C++ clang, trình liên kết lld và các công cụ LLVM"
PKG_LICENSE="Apache-2.0 WITH LLVM-exception"
PKG_VERSION=21.1.8
PKG_REVISION=1
PKG_SRCURL="https://github.com/llvm/llvm-project/releases/download/llvmorg-$PKG_VERSION/llvm-project-$PKG_VERSION.src.tar.xz"
PKG_SHA256=4633a23617fa31a3ea51242586ea7fb1da7140e426bd62fc164261fe036aa142
PKG_DEPENDS="libc++, ndk-sysroot, bash"
PKG_BUILD_IN_SRC=0

pkg_configure() {
  command -v cmake >/dev/null && command -v ninja >/dev/null || die "clang: cần cmake và ninja trên máy build"
  local ndk="${ANDROID_NDK_HOME:-${ANDROID_NDK_ROOT:-}}" abi triple host="$WORK/host"
  local toolchain_file
  local -a extra=()

  # Tự tìm file toolchain cmake của NDK (không hardcode path)
  toolchain_file=$(find "$ndk" -name "android.toolchain.cmake" -type f 2>/dev/null | head -n1 || true)
  [ -n "$toolchain_file" ] || die "clang: thiếu toolchain file của NDK (tìm trong $ndk)"
  log "clang: dùng toolchain $toolchain_file"

  case "$ARCH" in
    aarch64) abi=arm64-v8a;   triple="aarch64-unknown-linux-android$ANDROID_API"; _tarch=AArch64 ;;
    arm)     abi=armeabi-v7a; triple="armv7a-unknown-linux-androideabi$ANDROID_API"; _tarch=ARM ;;
    i686)    abi=x86;         triple="i686-unknown-linux-android$ANDROID_API"; _tarch=X86 ;;
    x86_64)  abi=x86_64;      triple="x86_64-unknown-linux-android$ANDROID_API"; _tarch=X86 ;;
    *) die "clang: kiến trúc không hỗ trợ: $ARCH" ;;
  esac

  # Máy 32-bit (arm, i686): làm như libllvm của Termux (build.sh: TERMUX_ARCH_BITS == 32).
  #  - LLVM_FORCE_SMALLFILE_FOR_ANDROID: không đặt _FILE_OFFSET_BITS=64 (bionic 32-bit không hợp với nó).
  #  - CROSS_TOOLCHAIN_FLAGS_LLVM_NATIVE: truyền LLVM_NATIVE_TOOL_DIR cả cho bản NATIVE mà LLVM tự cấu hình lúc ninja chạy,
  #    để nó dùng tblgen đã dựng ở trên thay vì tự dựng lại.
  case "$ARCH" in
    arm|i686) extra+=(-DLLVM_FORCE_SMALLFILE_FOR_ANDROID=on "-DCROSS_TOOLCHAIN_FLAGS_LLVM_NATIVE=-DLLVM_NATIVE_TOOL_DIR=$host/bin") ;;
  esac

  # 1) công cụ tblgen chạy trên máy build (host)
  log "clang: dựng tblgen cho máy build"
  env -u CC -u CXX -u CFLAGS -u CXXFLAGS -u CPPFLAGS -u LDFLAGS cmake -G Ninja -S "$SRC_DIR/llvm" -B "$host" \
    -DCMAKE_BUILD_TYPE=Release -DCMAKE_C_COMPILER=gcc -DCMAKE_CXX_COMPILER=g++ \
    -DLLVM_ENABLE_PROJECTS='clang;lld' -DLLVM_TARGETS_TO_BUILD=X86 \
    -DLLVM_INCLUDE_TESTS=OFF -DLLVM_INCLUDE_BENCHMARKS=OFF -DLLVM_INCLUDE_EXAMPLES=OFF -DLLVM_INCLUDE_DOCS=OFF \
    || die "clang: cấu hình host thất bại"
  env -u CC -u CXX -u CFLAGS -u CXXFLAGS -u CPPFLAGS -u LDFLAGS ninja -C "$host" -j"$JOBS" \
    llvm-tblgen llvm-min-tblgen clang-tblgen || die "clang: dựng tblgen thất bại"

  # 2) cấu hình bản đích
  log "clang: cấu hình $ARCH ($triple)"
  env -u CC -u CXX -u AR -u RANLIB -u NM -u STRIP -u CFLAGS -u CXXFLAGS -u CPPFLAGS -u LDFLAGS \
  cmake -G Ninja -S "$SRC_DIR/llvm" -B "$BUILD_DIR" \
    -DCMAKE_TOOLCHAIN_FILE="$toolchain_file" \
    -DANDROID_ABI="$abi" -DANDROID_PLATFORM="android-$ANDROID_API" -DANDROID_STL=c++_shared \
    -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX="$SCRATCH_PREFIX" \
    -DCMAKE_EXE_LINKER_FLAGS="-Wl,-z,max-page-size=16384 -Wl,-rpath,$SCRATCH_PREFIX/lib" \
    -DCMAKE_SHARED_LINKER_FLAGS="-Wl,-z,max-page-size=16384 -Wl,-rpath,$SCRATCH_PREFIX/lib" \
    -DLLVM_TABLEGEN="$host/bin/llvm-tblgen" \
    -DLLVM_MIN_TBLGEN="$host/bin/llvm-min-tblgen" \
    -DCLANG_TABLEGEN="$host/bin/clang-tblgen" \
    -DLLVM_NATIVE_TOOL_DIR="$host/bin" \
    "${extra[@]}" \
    -DCROSS_TOOLCHAIN_FLAGS_NATIVE="-DCMAKE_C_COMPILER=gcc;-DCMAKE_CXX_COMPILER=g++" \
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

# Chạy ninja mà không mang biến môi trường của đích (CC/CFLAGS/... do env.sh đặt). Lý do: LLVM cross-build tự cấu hình thư mục
# build/NATIVE (công cụ chạy trên máy build, dùng gcc) NGAY LÚC ninja chạy, và CMake lấy CFLAGS trong môi trường làm cờ gốc
# cho lần cấu hình đầu tiên. Nên cờ của đích (arm: -march=armv7-a -mfpu=neon -mfloat-abi=softfp -mthumb; i686: -march=i686
# -msse3 ...) lọt vào gcc của máy host và gcc từ chối biên dịch ("Configuring NATIVE LLVM... FAILED"). aarch64 không lỗi vì
# cờ chỉ là -Os -fPIC. Bước cấu hình ở trên đã tự bỏ các biến này nên cờ của bản đích không bị ảnh hưởng.
_host_env() { env -u CC -u CXX -u AR -u RANLIB -u NM -u STRIP -u CFLAGS -u CXXFLAGS -u CPPFLAGS -u LDFLAGS "$@"; }

pkg_make() { _host_env ninja -C "$BUILD_DIR" -j"$JOBS" || die "clang: ninja thất bại"; }

pkg_make_install() {
  _host_env DESTDIR="$STAGE" ninja -C "$BUILD_DIR" install || die "clang: ninja install thất bại"
}

pkg_post_install() {   # cwd = $STAGE$SCRATCH_PREFIX
  local ndk="${ANDROID_NDK_HOME:-${ANDROID_NDK_ROOT:-}}" major="${PKG_VERSION%%.*}" carch="$ARCH" rt t
  # bản dev của LLVM không cần trên máy
  # Giữ include/llvm + include/llvm-c (gói rust dựng rustc_llvm với libLLVM này); bỏ header clang/lld và phần còn lại
  rm -rf lib/cmake share/man share/doc share/opt-viewer share/clang/bash-autocomplete.sh
  find include -mindepth 1 -maxdepth 1 ! -name llvm ! -name llvm-c -exec rm -rf {} + 2>/dev/null || true
  [ -f include/llvm/Config/llvm-config.h ] || die "clang: thiếu include/llvm/Config/llvm-config.h sau install"
  # libLLVM-<major>.so là tên mà llvm-config (--link-shared) và rustc cần
  if [ ! -e "lib/libLLVM-$major.so" ]; then
    rt=$(ls lib/libLLVM.so lib/libLLVM.so.* lib/libLLVM-*.so 2>/dev/null | head -n1)
    [ -n "$rt" ] || die "clang: không thấy libLLVM*.so trong lib/"
    ln -sf "$(basename "$rt")" "lib/libLLVM-$major.so"
  fi
  # llvm-config tĩnh (script bash như libllvm của Termux; LLVM_CONFIG_PREFIX đổi gốc khi dùng lúc build)
  sed -e "s|@PKG_VERSION@|$PKG_VERSION|g" -e "s|@SCRATCH_PREFIX@|$SCRATCH_PREFIX|g" \
      -e "s|@LLVM_TRIPLE@|${CLANG_TRIPLE}${ANDROID_API}|g" "$PKG_DIR/llvm-config.in" > bin/llvm-config
  chmod 755 bin/llvm-config
  rm -f lib/*.a
  for t in clang cc c++ cpp gcc g++; do ln -sf "clang-$major" "bin/$t"; done
  ln -sf clang-$major bin/clang++
  ln -sf ld.lld bin/ld
  ln -sfn "$major" lib/clang/latest

  # Như Termux: tên có tiền tố triple là wrapper chọn đúng --target (kèm API)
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

  # libclang_rt.builtins: lấy sẵn từ NDK
  rt=$(ls "$ndk"/toolchains/llvm/prebuilt/linux-x86_64/lib/clang/*/lib/linux/libclang_rt.builtins-"$carch"-android.a 2>/dev/null | head -n1)
  [ -n "$rt" ] || die "clang: không thấy libclang_rt.builtins-$carch-android.a trong NDK"
  mkdir -p "lib/clang/$major/lib/linux"
  cp -L "$rt" "lib/clang/$major/lib/linux/"
  [ -d "lib/clang/$major/include" ] || die "clang: thiếu lib/clang/$major/include (phiên bản resource dir khác?)"
}