# Rust 1.100.0 (rustc + cargo + rustdoc + rustfmt + clippy) chạy TRÊN máy Android — theo công thức rust của Termux.
# Cross-build bằng x.py stage 2: host = target = kiến trúc đang dựng (aarch64-linux-android...). Dùng đủ patch của Termux
# (0002-0005, 0007-0010 + syncfs.c + force-allow-edit-vendor + openssl-probe theo prefix; 0001 làm bằng sed theo ANDROID_API).
# Khác Termux (rút gọn cho CI/thời gian): chỉ rust-std của chính kiến trúc này (không đủ 4 target Android), không wasm,
# không rust-docs/rustc-dev/rust-src/rust-analyzer/profiler. Muốn thêm: sửa [build] target và tools trong pkg_configure.
# Máy build cần: rustup (bootstrap 1.99.0, tự cài), python3, cmake, ninja, libssl-dev, và LLVM 21 cho máy build
# (/usr/lib/llvm-21: apt llvm-21-dev từ apt.llvm.org; hoặc SCRATCH_HOST_LLVM_DIR=<thư mục>).
# Cần gói clang bản mới (giữ header LLVM + llvm-config): rust liên kết động libLLVM-21.so của clang như Termux liên kết libllvm.
# Rất tốn thời gian/RAM/đĩa (vài giờ mỗi kiến trúc): workflow bật zram + dọn đĩa khi dựng gói này. Chưa build thử.
PKG_HOMEPAGE=https://www.rust-lang.org/
PKG_DESCRIPTION="Ngôn ngữ lập trình hệ thống Rust: rustc, cargo, rustdoc, rustfmt, clippy"
PKG_LICENSE="MIT"
PKG_VERSION=1.100.0
PKG_REVISION=0
PKG_SRCURL="https://static.rust-lang.org/dist/rustc-${PKG_VERSION}-src.tar.xz"
PKG_SHA256=90dab90b8084eb57c35ae2b1d0b70c8e5138ace6023b22c60a5a400f586f63b2
PKG_DEPENDS="clang, libc++, libandroid-execinfo, openssl, ca-certificates"
PKG_BUILD_IN_SRC=0

pkg_patch() {   # cwd = SRC_DIR; các *.patch trong packages/rust đã được áp dụng trước bước này
  # 0001-set-TERMUX_PKG_API_LEVEL: NDK compiler của bootstrap dùng API của ta thay vì 21
  sed_checked src/bootstrap/src/utils/cc_detect.rs -e "s|let api_level = \"21\";|let api_level = \"$ANDROID_API\";|"

  # Như Termux khi prefix khác com.termux: cho phép sửa vendor (force-allow-edit-vendor.diff) rồi đổi đường dẫn Termux trong nguồn.
  # Termux chỉ vá một bản openssl-probe bằng [patch.crates-io]; nhưng vendor có thể chứa nhiều bản (0.1.x, 0.2.x) và crate khác,
  # bản không được [patch] phủ vẫn mang '/data/data/com.termux/files/usr' vào cargo/rustc. Ở đây thay trực tiếp mọi chỗ trong nguồn,
  # và với crate trong vendor thì xóa danh sách checksum file của crate đó để cargo không báo "file đã bị sửa".
  patch --silent -p1 < "$PKG_DIR/force-allow-edit-vendor.diff" || die "rust: force-allow-edit-vendor.diff lỗi"
  local orig='/data/data/com.termux/files/usr' f rel crate cj n=0
  while IFS= read -r f; do
    rel="${f#"$SRC_DIR"/}"
    sed -i -e "s|$orig|$SCRATCH_PREFIX|g" "$f"
    n=$((n+1)); log "rust: đã thay đường dẫn Termux trong $rel"
    case "$rel" in
      vendor/*)
        crate="${rel#vendor/}"; crate="${crate%%/*}"; cj="$SRC_DIR/vendor/$crate/.cargo-checksum.json"
        [ ! -f "$cj" ] || python3 - "$cj" <<'PY' || die "rust: không sửa được $cj"
import json, sys
p = sys.argv[1]
d = json.load(open(p))
d["files"] = {}
json.dump(d, open(p, "w"))
PY
        ;;
    esac
  done < <(grep -rIlF "$orig" "$SRC_DIR" --exclude-dir=.git --exclude-dir=target 2>/dev/null || true)
  [ "$n" -gt 0 ] || die "rust: không thấy '$orig' trong nguồn (nguồn đổi phiên bản? kiểm tra lại openssl-probe)"
  # Còn sót chuỗi com.termux dạng khác thì ghi ra để biết (gói sẽ bị step_massage từ chối nếu nó lọt vào binary)
  { grep -rIlF "com.termux" "$SRC_DIR" --exclude-dir=.git --exclude-dir=target 2>/dev/null || true; } | head -20 | while IFS= read -r f; do
    warn "rust: nguồn còn 'com.termux' trong ${f#"$SRC_DIR"/}"
  done || true
}

pkg_configure() {   # cwd = BUILD_DIR; mọi biến export ở đây còn dùng ở pkg_make_install (cùng subshell)
  local T="$RUST_TARGET" up ndk="${ANDROID_NDK_HOME:-${ANDROID_NDK_ROOT:-}}"
  [ -n "$T" ] || die "rust: kiến trúc không hỗ trợ: $ARCH"
  up="${T//-/_}"; up="${up^^}"
  local cc="$CC" cxx="$CXX" ar="$AR" ranlib="$RANLIB"
  local c
  for c in python3 cmake ninja rustup; do command -v "$c" >/dev/null || die "rust: cần '$c' trên máy build"; done

  # 1) phụ thuộc đích (từ gói clang bản mới)
  [ -f "$DEPROOT/bin/llvm-config" ] && [ -f "$DEPROOT/include/llvm/Config/llvm-config.h" ] \
    || die "rust: gói clang chưa có llvm-config/header LLVM -> dựng lại clang (bản revision 1 trở lên) rồi dựng rust"
  local libllvm
  libllvm=$(ls "$DEPROOT"/lib/libLLVM-*.so 2>/dev/null | head -n1)
  [ -n "$libllvm" ] || die "rust: không thấy $DEPROOT/lib/libLLVM-*.so (gói clang)"
  [ -f "$DEPROOT/lib/libc++_shared.so" ] || die "rust: thiếu libc++_shared.so (gói libc++)"
  [ -f "$DEPROOT/lib/libandroid-execinfo.so" ] || die "rust: thiếu libandroid-execinfo.so"

  # 2) LLVM của máy build (cho phần rustc chạy trên máy build trong stage 1)
  local hl="${SCRATCH_HOST_LLVM_DIR:-/usr/lib/llvm-21}"
  [ -x "$hl/bin/llvm-config" ] || die "rust: không thấy $hl/bin/llvm-config (cài llvm-21-dev từ apt.llvm.org hoặc đặt SCRATCH_HOST_LLVM_DIR)"
  mkdir -p "$WORK/bin"
  # Bộ lọc dùng chung cho cả hai wrapper: libLLVM của gói clang chỉ dựng AArch64/ARM/X86, nhưng llvm-config của máy build
  # (và llvm-config của Termux) liệt kê đủ mọi target -> rustc_llvm bật cfg cho AMDGPU/AVR/LoongArch/M68k... và liên kết lỗi
  # ("undefined reference: LLVMInitializeAMDGPUTargetInfo"). Termux không gặp vì libllvm của họ dựng LLVM_TARGETS_TO_BUILD=all.
  cat > "$WORK/bin/llvm-config-filter.sh" <<'FILTER'
llvm_config_filter() {   # tham số = đối số gốc của llvm-config; stdin = đầu ra của llvm-config thật
  local out; out=$(cat)
  case " $* " in
    *" --components "*)
      tr ' ' '\n' <<<"$out" | grep -v -E '^(amdgpu|arc|avr|bpf|csky|hexagon|lanai|loongarch|m68k|mips|msp430|nvptx|powerpc|riscv|sparc|spirv|systemz|ve|webassembly|xcore|xtensa)(asmparser|codegen|desc|disassembler|info|utils|targetmca)?$' | tr '\n' ' '
      echo ;;
    *" --targets-built "*) echo "AArch64 ARM X86" ;;
    *) echo "$out" ;;
  esac
}
FILTER
  cat > "$WORK/bin/host-llvm-config" <<HOSTCFG
#!/bin/bash
. "$WORK/bin/llvm-config-filter.sh"
out=\$("$hl/bin/llvm-config" "\$@") || exit
llvm_config_filter "\$@" <<<"\$out"
HOSTCFG
  # llvm-config của gói clang là script có shebang theo prefix trên máy Android -> chạy bằng bash và đổi gốc về DEPROOT
  cat > "$WORK/bin/target-llvm-config" <<TGTCFG
#!/bin/bash
. "$WORK/bin/llvm-config-filter.sh"
export LLVM_CONFIG_PREFIX="$DEPROOT"
out=\$(bash "$DEPROOT/bin/llvm-config" "\$@") || exit
llvm_config_filter "\$@" <<<"\$out"
TGTCFG
  chmod +x "$WORK/bin/host-llvm-config" "$WORK/bin/target-llvm-config"
  # x.py (Assemble stage 2) sao chép llc, opt, llvm-cov, llvm-*... từ THƯ MỤC CHỨA llvm-config của đích. Ở Termux llvm-config nằm
  # cạnh các công cụ LLVM (libllvm); ở đây llvm-config là wrapper trong $WORK/bin nên thiếu chúng
  # ("src.symlink_metadata() failed ... $WORK/bin/llvm-cov"). Trỏ các công cụ của gói clang (đích) vào cùng thư mục.
  local llvm_tool
  for llvm_tool in "$DEPROOT"/bin/*; do
    [ -e "$WORK/bin/$(basename "$llvm_tool")" ] || ln -s "$llvm_tool" "$WORK/bin/$(basename "$llvm_tool")"
  done
  [ -e "$WORK/bin/llvm-cov" ] || die "rust: gói clang thiếu llvm-cov (cần dựng clang với công cụ LLVM mặc định)"
  "$WORK/bin/target-llvm-config" --version >/dev/null || die "rust: target llvm-config chạy lỗi"
  log "rust: LLVM đích $("$WORK/bin/target-llvm-config" --version), LLVM máy build $("$WORK/bin/host-llvm-config" --version)"

  # 3) rustc/cargo bootstrap (N-1 như Termux; không có thì dùng stable)
  local bs=1.99.0 rustc cargo
  if ! rustup toolchain install "$bs" --profile minimal >&2; then
    warn "rust: bootstrap $bs không có, dùng stable"
    bs=stable
    rustup toolchain install stable --profile minimal >&2 || die "rust: không cài được toolchain bootstrap"
  fi
  rustc=$(rustup which --toolchain "$bs" rustc) || die "rust: rustup which rustc lỗi"
  cargo=$(rustup which --toolchain "$bs" cargo) || die "rust: rustup which cargo lỗi"
  export PATH="$(dirname "$rustc"):$PATH"

  # 4) "NDK giả": bootstrap tìm <triple><api>-clang trong NDK; trỏ vào wrapper sysroot đã vá, còn lại symlink về NDK thật
  local tcdir="$ndk/toolchains/llvm/prebuilt/linux-x86_64" shim="$WORK/ndk-shim" sb f
  sb="$shim/toolchains/llvm/prebuilt/linux-x86_64"
  rm -rf "$shim"; mkdir -p "$sb/bin"
  for f in "$tcdir"/bin/*; do ln -sf "$f" "$sb/bin/$(basename "$f")"; done
  for f in sysroot lib; do ln -sfn "$tcdir/$f" "$sb/$f"; done
  rm -f "$sb/bin/${CLANG_TRIPLE}${ANDROID_API}-clang" "$sb/bin/${CLANG_TRIPLE}${ANDROID_API}-clang++"
  ln -s "$cc"  "$sb/bin/${CLANG_TRIPLE}${ANDROID_API}-clang"
  ln -s "$cxx" "$sb/bin/${CLANG_TRIPLE}${ANDROID_API}-clang++"

  # 5) thư viện phụ cho rustc đích (như Termux: dùng thư mục riêng thay vì -L$PREFIX/lib)
  export RUST_LIBDIR="$BUILD_DIR/_lib"
  mkdir -p "$RUST_LIBDIR"
  ln -sf "$libllvm" "$RUST_LIBDIR/"
  ln -sf "$DEPROOT/lib/libc++_shared.so" "$DEPROOT/lib/libandroid-execinfo.so" "$RUST_LIBDIR/"
  "$cc" $CPPFLAGS -c "$PKG_DIR/syncfs.c" -o "$BUILD_DIR/syncfs.o" || die "rust: biên dịch syncfs.c lỗi"
  "$ar" rcu "$RUST_LIBDIR/libsyncfs.a" "$BUILD_DIR/syncfs.o"

  local rf="-L$RUST_LIBDIR -C link-arg=-lc++_shared -C link-arg=-l:libsyncfs.a -C link-arg=-landroid-execinfo"
  rf="$rf -C link-arg=-Wl,-rpath=$SCRATCH_PREFIX/lib -C link-arg=-Wl,--enable-new-dtags"
  [ "$ARCH" != x86_64 ] || rf="$rf -C link-arg=$("$cc" -print-libgcc-file-name)"   # __lttf2 trên x86_64
  export "CARGO_TARGET_${up}_RUSTFLAGS=$rf"
  export "${up}_OPENSSL_DIR=$DEPROOT"
  # Môi trường của toolchain đích không được lọt vào phần build trên máy host (và pkg-config trỏ vào DEPROOT sẽ phá host build)
  # nhớ lại để khôi phục sau x.py (step_massage cần STRIP/READELF...)
  _S_CC=$CC _S_CXX=$CXX _S_AR=$AR _S_RANLIB=$RANLIB _S_NM=$NM _S_STRIP=$STRIP _S_OBJCOPY=$OBJCOPY _S_OBJDUMP=$OBJDUMP _S_READELF=$READELF _S_LD=$LD
  _S_CFLAGS=$CFLAGS _S_CXXFLAGS=$CXXFLAGS _S_CPPFLAGS=$CPPFLAGS _S_LDFLAGS=$LDFLAGS
  unset CC CXX AR RANLIB NM STRIP OBJCOPY OBJDUMP READELF LD CFLAGS CXXFLAGS CPPFLAGS LDFLAGS PKG_CONFIG PKG_CONFIG_LIBDIR PKG_CONFIG_SYSROOT_DIR

  # 6) bootstrap.toml (theo bootstrap.toml của Termux, rút gọn)
  cat > "$BUILD_DIR/bootstrap.toml" <<TOML
# theo bootstrap.toml của Termux
change-id = 140732
profile = "dist"

[llvm]
download-ci-llvm = false
link-shared = true

[build]
host = ["$T"]
target = ["$T"]
rustc = "$rustc"
cargo = "$cargo"
python = "python3"
extended = true
docs = false
tools = ["cargo", "clippy", "rustdoc", "rustfmt"]
sanitizers = false
android-ndk = "$shim"

[install]
prefix = "$SCRATCH_PREFIX"
sysconfdir = "etc"
docdir = "share/doc/rust"

[rust]
optimize = true
debug = false
codegen-units = 0
jemalloc = false
channel = "stable"
rpath = false
lld = false

[target.x86_64-unknown-linux-gnu]
llvm-config = "$WORK/bin/host-llvm-config"
rpath = true

[target.$T]
llvm-config = "$WORK/bin/target-llvm-config"
cc = "$cc"
cxx = "$cxx"
ar = "$ar"
ranlib = "$ranlib"
linker = "$cc"

[dist]
src-tarball = false
compression-formats = ["gz"]
TOML
  log "rust: bootstrap.toml cho $T ($bs)"
}

pkg_make() { :; }   # x.py install bên dưới tự dựng stage 1 + stage 2 (một lần cho cả hai bước)

pkg_make_install() {
  DESTDIR="$STAGE" python3 "$SRC_DIR/x.py" install --config "$BUILD_DIR/bootstrap.toml" --stage 2 -j "$JOBS" \
    || die "rust: x.py install thất bại"
  # khôi phục môi trường toolchain cho step_massage/step_pack
  CC=$_S_CC CXX=$_S_CXX AR=$_S_AR RANLIB=$_S_RANLIB NM=$_S_NM STRIP=$_S_STRIP OBJCOPY=$_S_OBJCOPY OBJDUMP=$_S_OBJDUMP READELF=$_S_READELF LD=$_S_LD
  CFLAGS=$_S_CFLAGS CXXFLAGS=$_S_CXXFLAGS CPPFLAGS=$_S_CPPFLAGS LDFLAGS=$_S_LDFLAGS
  export CC CXX AR RANLIB NM STRIP OBJCOPY OBJDUMP READELF LD CFLAGS CXXFLAGS CPPFLAGS LDFLAGS
}

pkg_post_install() {   # cwd = $STAGE$SCRATCH_PREFIX
  local T="$RUST_TARGET" f runpath
  [ -x bin/rustc ] && [ -x bin/cargo ] || die "rust: thiếu bin/rustc hoặc bin/cargo sau install"
  # libstd/libtest .so cũng cần thấy trong lib/ (RUNPATH của rustc/cargo là $PREFIX/lib)
  for f in lib/rustlib/"$T"/lib/*.so; do [ -e "$f" ] && ln -sf "rustlib/$T/lib/$(basename "$f")" "lib/$(basename "$f")"; done
  ln -sf lld bin/rust-lld   # lld nằm trong gói clang
  # Như TERMUX_PKG_RM_AFTER_INSTALL của Termux: bootstrap chép công cụ LLVM vào bin/, các file này thuộc gói clang
  rm -f bin/llc bin/opt bin/sh bin/llvm-*
  rm -rf lib/rustlib/components lib/rustlib/install.log lib/rustlib/uninstall.sh lib/rustlib/rust-installer-version \
         lib/rustlib/manifest-* lib/rustlib/x86_64-unknown-linux-gnu

  # Chẩn đoán: nếu còn com.termux trong file nào thì in ra (step_massage sẽ từ chối gói)
  { grep -rlaF "com.termux" . 2>/dev/null || true; } | head -10 | while IFS= read -r f; do
    warn "rust: com.termux trong $f: $(LC_ALL=C grep -aoE '.{0,50}com\.termux.{0,50}' "$f" | head -3 | tr '\n' '|' || true)"
  done || true

  runpath=$("$READELF" -d bin/cargo | sed -ne 's|.*RUNPATH.*\[\(.*\)\].*|\1|p')
  [ "$runpath" = "$SCRATCH_PREFIX/lib" ] || die "rust: RUNPATH của cargo là '$runpath', cần '$SCRATCH_PREFIX/lib'"
}
