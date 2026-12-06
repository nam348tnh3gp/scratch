# shellcheck shell=bash
# Các bước build mặc định. Công thức packages/<tên>/build.sh có thể ghi đè bằng hook:
#   pkg_fetch_extra  pkg_patch  pkg_pre_configure  pkg_configure  pkg_make  pkg_make_install  pkg_post_install
# Mọi bước chạy chung một subshell nên biến đặt trong hook vẫn còn ở bước sau.

has_hook() { declare -F "$1" >/dev/null; }

step_fetch() {
  if [ "${PKG_NO_SOURCE:-0}" = 1 ]; then SRC_ARCHIVE=""; return 0; fi   # gói tự chứa mã nguồn trong packages/<tên>/
  [ -n "${PKG_SRCURL:-}" ] || die "$PKG_NAME: thiếu PKG_SRCURL"
  fetch_verified "$PKG_SRCURL" "$(basename "$PKG_SRCURL")" "${PKG_SHA256:-}"
  SRC_ARCHIVE="$FETCHED"
  if has_hook pkg_fetch_extra; then pkg_fetch_extra; fi
}

step_extract() {
  rm -rf "$SRC_DIR"; mkdir -p "$SRC_DIR" "$BUILD_DIR" "$STAGE"
  if [ "${PKG_NO_SOURCE:-0}" = 1 ]; then
    :
  elif [ "${PKG_SKIP_EXTRACT:-0}" = 1 ]; then
    cp "$SRC_ARCHIVE" "$SRC_DIR/"          # nguồn không phải tarball (vd. cacert.pem)
  else
    tar -xf "$SRC_ARCHIVE" -C "$SRC_DIR" --strip-components=1
  fi
  if [ "${PKG_BUILD_IN_SRC:-0}" = 1 ]; then BUILD_DIR="$SRC_DIR"; fi
}

step_patch() {
  local p
  for p in "$PKG_DIR"/*.patch; do
    [ -f "$p" ] || continue
    log "vá $(basename "$p")"
    subst < "$p" | patch -d "$SRC_DIR" -p1 --batch --forward -s || die "patch lỗi: $p"
  done
  if has_hook pkg_patch; then (cd "$SRC_DIR" && pkg_patch); fi
}

step_configure() {
  if has_hook pkg_pre_configure; then (cd "$SRC_DIR" && pkg_pre_configure); fi
  cd "$BUILD_DIR"
  if has_hook pkg_configure; then pkg_configure; return; fi
  local args=(--prefix="$SCRATCH_PREFIX" --sysconfdir="$SCRATCH_PREFIX/etc"
              --localstatedir="$SCRATCH_PREFIX/var" --disable-nls)
  if [ -n "$HOST_TRIPLE" ]; then
    args+=(--host="$HOST_TRIPLE" --build="$(gcc -dumpmachine)")
  fi
  # Smoke-test cross compiler/linker trước configure; không chạy binary target.
  local ctest="$BUILD_DIR/.scratch-cc-test.c" cbin="$BUILD_DIR/.scratch-cc-test"
  printf '%s\n' 'int main(void) { return 0; }' > "$ctest"
  log "Kiểm tra cross compiler: $CC"
  if ! "$CC" $CPPFLAGS $CFLAGS "$ctest" $LDFLAGS -o "$cbin"; then
    die "$PKG_NAME: cross compiler/linker test thất bại; xem command ở log phía trên"
  fi
  rm -f "$ctest" "$cbin"

  if ! "$SRC_DIR/configure" "${args[@]}" "${PKG_CONFIGURE_ARGS[@]}"; then
    local cfglog="$BUILD_DIR/config.log"
    if [ -f "$cfglog" ]; then
      log "$PKG_NAME: trích lỗi compiler/linker trong config.log:"
      grep -n -B 12 -A 25 -E 'conftest|error:|undefined reference|clang:|ld.lld:' "$cfglog" | tail -n 160 >&2 || true
      log "config.log tail:"
      tail -n 50 "$cfglog" >&2
    fi
    die "$PKG_NAME: configure thất bại (chạy với --keep để giữ config.log)"
  fi
}

step_make() {
  cd "$BUILD_DIR"
  if has_hook pkg_make; then pkg_make; else make -j"$JOBS"; fi
}

step_install() {
  cd "$BUILD_DIR"
  if has_hook pkg_make_install; then pkg_make_install; else make install DESTDIR="$STAGE"; fi
  if has_hook pkg_post_install; then (cd "$STAGE$SCRATCH_PREFIX" && pkg_post_install); fi
}

# Tương đương termux_step_massage: dọn, strip, sửa shebang, kiểm tra đường dẫn cứng.
# Kiểm tra ELF sau khi dựng, để lỗi dạng "cannot locate symbol __aarch64_ldadd4_acq_rel / __eqtf2" (lúc chạy trên máy) dừng ngay ở CI:
# - aarch64: ký hiệu UND thuộc compiler-rt (outline atomics __aarch64_*, long double 128-bit __*tf*, số nguyên 128-bit __*ti*) không có trong bionic,
#   nên phải được liên kết tĩnh từ libclang_rt.builtins; thiếu = thư viện không nạp được (libtool hay bỏ builtins khi liên kết thư viện C++).
# - mọi kiến trúc: DT_NEEDED không có trong gói, không có trong phụ thuộc đã nạp (DEPROOT) và không phải thư viện hệ thống Android -> cảnh báo.
ELF_BUILTIN_RE='^(__aarch64_[a-z0-9_]+|__(add|sub|mul|div|neg|eq|ne|lt|le|gt|ge|unord|cmp)tf[0-9]|__(extend|trunc)[a-z0-9]*tf[a-z0-9]*|__(float|fixuns|fix)[a-z0-9]*(tf|ti)[a-z0-9]*|__(u?div|u?mod|mulo|mul|ashl|ashr|lshr)ti[0-9])$'
ELF_SYSTEM_LIB_RE='^(libc|libm|libdl|liblog|libandroid|libz|libstdc\+\+|libEGL|libGLESv[123]|libOpenSLES|libvulkan|libjnigraphics|libmediandk|libnativewindow|libaaudio|libcamera2ndk|libbinder_ndk|libnativehelper|libsync|libandroid_runtime)\.so$'
audit_elf() {   # audit_elf <file> <root>
  local f="$1" root="$2" rel syms miss need
  rel="${f#"$root"/}"
  if [ "$ARCH" = aarch64 ]; then
    syms=$("$READELF" --dyn-syms -W "$f" 2>/dev/null | awk '$7=="UND"{n=$8; sub(/@.*/,"",n); print n}') || true
    miss=$(grep -E "$ELF_BUILTIN_RE" <<<"$syms" | sort -u | head -6 | tr '\n' ' ') || true
    [ -z "$miss" ] || die "$PKG_NAME: $rel thiếu hàm compiler-rt (không có trong bionic): ${miss}-> thiếu libclang_rt.builtins khi liên kết"
  fi
  for need in $("$READELF" -d -W "$f" 2>/dev/null | sed -n 's/.*(NEEDED).*\[\(.*\)\].*/\1/p'); do
    if [[ "$need" =~ $ELF_SYSTEM_LIB_RE ]]; then continue; fi
    [ -e "$root/lib/$need" ] || [ -e "$DEPROOT/lib/$need" ] || [ -e "$(dirname "$f")/$need" ] \
      || warn "$PKG_NAME: $rel cần $need nhưng không có trong gói hay phụ thuộc đã nạp (thiếu PKG_DEPENDS?)"
  done
}

step_massage() {
  local root="$STAGE$SCRATCH_PREFIX" f outside rel leaks
  [ -d "$root" ] || die "$PKG_NAME: không có $root sau install (make install bỏ qua DESTDIR/prefix?)"

  outside=$(find "$STAGE" \( -type f -o -type l \) -not -path "$root/*" | head -5)
  [ -z "$outside" ] || die "$PKG_NAME: có file nằm ngoài prefix: $outside"

  rm -rf "$root"/share/doc "$root"/share/info "$root"/share/locale "$root"/share/gtk-doc
  find "$root" -name '*.la' -delete

  while IFS= read -r f; do
    rel="${f#"$root"/}"
    if is_elf "$f"; then
      case "$f" in *.a) ;; *) "$STRIP" --strip-unneeded "$f" 2>/dev/null || true ;; esac
      # Cảnh báo đường dẫn cứng ngoài prefix (nguyên nhân hay gặp: /tmp, /etc, /usr, /bin).
      leaks=$(LC_ALL=C grep -aoE '(^|[^A-Za-z0-9_./-])/(etc|usr|tmp|var|bin|sbin)(/[A-Za-z0-9_.+-]+)*' "$f" \
                | sed 's|^[^/]*||' | sort -u | head -8 | tr '\n' ' ' || true)
      [ -z "$leaks" ] || warn "$PKG_NAME: $rel chứa đường dẫn ngoài prefix: $leaks"
      case "$f" in *.a) ;; *) audit_elf "$f" "$root" ;; esac
    elif [ "$(head -c2 "$f" 2>/dev/null)" = '#!' ]; then
      case "$rel" in
        bin/*|sbin/*|libexec/*)
          sed -i -E \
            -e "1s@^#![[:space:]]*(/usr)?/bin/env[[:space:]]+([^[:space:]]+)@#!$SCRATCH_PREFIX/bin/\\2@" \
            -e "1s@^#![[:space:]]*(/usr)?/bin/([^[:space:]/]+)@#!$SCRATCH_PREFIX/bin/\\2@" "$f" ;;
      esac
    fi
  done < <(find "$root" -type f)

  if grep -rlaF "com.termux" "$root" 2>/dev/null | head -3 | grep -q .; then
    die "$PKG_NAME: vẫn còn chuỗi com.termux trong gói"
  fi
}

step_pack() {
  local ver="$PKG_VERSION-${PKG_REVISION:-0}" deps
  deps=$(echo "${PKG_DEPENDS:-}" | tr ',' '\n' | sed -E 's/\([^)]*\)//g; s/[[:space:]]//g' | grep -v '^$' | paste -sd, - || true)
  mkdir -p "$OUT_DIR"
  TGFN_APP_PACKAGE="$SCRATCH_APP_PACKAGE" \
    bash "$SCRIPT_DIR/make-deb.sh" "$PKG_NAME" "$ver" "$ARCH" "$STAGE$SCRATCH_PREFIX" "$OUT_DIR" \
    "$deps" "${PKG_DESCRIPTION:-$PKG_NAME}" >/dev/null
  log "đã tạo $OUT_DIR/${PKG_NAME}_${ver}_${ARCH}.deb"
}

# cmake_android <thư-mục-nguồn> [đối số cmake...] — cross-compile bằng cmake của máy build + toolchain file của NDK (như
# gói cmake). Chạy trong BUILD_DIR. Thư viện C++ liên kết libc++ tĩnh (không phụ thuộc gói libc++).
cmake_android() {
  local src="$1" ndk="${ANDROID_NDK_HOME:-${ANDROID_NDK_ROOT:-}}" abi; shift
  command -v cmake >/dev/null || die "$PKG_NAME: cần cmake trên máy build"
  [ -f "$ndk/build/cmake/android.toolchain.cmake" ] || die "$PKG_NAME: thiếu toolchain file của NDK"
  case "$ARCH" in
    aarch64) abi=arm64-v8a ;; arm) abi=armeabi-v7a ;; i686) abi=x86 ;; x86_64) abi=x86_64 ;;
    *) die "$PKG_NAME: kiến trúc không hỗ trợ: $ARCH" ;;
  esac
  local lf="-L$DEPROOT/lib -Wl,-rpath-link,$DEPROOT/lib -Wl,-rpath=$SCRATCH_PREFIX/lib -Wl,-z,max-page-size=16384 ${CMAKE_EXTRA_LDFLAGS:-}"
  env -u CC -u CXX -u AR -u RANLIB -u NM -u STRIP -u CFLAGS -u CXXFLAGS -u CPPFLAGS -u LDFLAGS \
  cmake -S "$src" -B "$BUILD_DIR" \
    -DCMAKE_TOOLCHAIN_FILE="$ndk/build/cmake/android.toolchain.cmake" \
    -DANDROID_ABI="$abi" -DANDROID_PLATFORM="android-$ANDROID_API" -DANDROID_STL=c++_static -DANDROID_ARM_NEON=ON \
    -DCMAKE_C_FLAGS="-I$DEPROOT/include -fPIC ${CMAKE_EXTRA_CFLAGS:-}" -DCMAKE_CXX_FLAGS="-I$DEPROOT/include -fPIC ${CMAKE_EXTRA_CFLAGS:-}" \
    -DCMAKE_EXE_LINKER_FLAGS="$lf" -DCMAKE_SHARED_LINKER_FLAGS="$lf" \
    -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX="$SCRATCH_PREFIX" -DCMAKE_INSTALL_LIBDIR=lib \
    -DCMAKE_FIND_ROOT_PATH="$DEPROOT" -DCMAKE_PREFIX_PATH="$DEPROOT" \
    -DCMAKE_SKIP_INSTALL_RPATH=ON -DCMAKE_POLICY_VERSION_MINIMUM=3.5 -DBUILD_TESTING=OFF \
    "$@" || die "$PKG_NAME: cmake cấu hình thất bại"
}

# Kiểm tra cross compiler trước configure kiểu autotools tự viết (x264, libvpx...) đã có trong step mặc định; ở đây không cần.

# meson_android <thư-mục-nguồn> [đối số meson...] — cross-compile bằng meson (file cross sinh tại chỗ, như packages/libdav1d).
# Cấu hình vào $BUILD_DIR/out; dùng meson_make / meson_install làm pkg_make / pkg_make_install.
meson_android() {
  local src="$1" fam cpu; shift
  command -v meson >/dev/null || die "$PKG_NAME: cần meson trên máy build"
  case "$ARCH" in
    aarch64) fam=aarch64 cpu=aarch64 ;; arm) fam=arm cpu=armv7 ;; i686) fam=x86 cpu=i686 ;; x86_64) fam=x86_64 cpu=x86_64 ;;
    *) die "$PKG_NAME: kiến trúc không hỗ trợ: $ARCH" ;;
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
[properties]
needs_exe_wrapper = true
[built-in options]
c_args = ['-I$DEPROOT/include', '-fPIC']
cpp_args = ['-I$DEPROOT/include', '-fPIC']
c_link_args = ['-L$DEPROOT/lib', '-Wl,-rpath=$SCRATCH_PREFIX/lib', '-Wl,-z,max-page-size=16384']
cpp_link_args = ['-L$DEPROOT/lib', '-Wl,-rpath=$SCRATCH_PREFIX/lib', '-Wl,-z,max-page-size=16384', '-static-libstdc++']
CF
  meson setup "$BUILD_DIR/out" "$src" --cross-file "$BUILD_DIR/cross.txt" --prefix="$SCRATCH_PREFIX" --libdir=lib \
    --buildtype=release "$@" || die "$PKG_NAME: meson thất bại"
}
meson_make() { ninja -C "$BUILD_DIR/out" -j"$JOBS"; }
meson_install() { DESTDIR="$STAGE" ninja -C "$BUILD_DIR/out" install; }
