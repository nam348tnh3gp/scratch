# shellcheck shell=bash
# Prefix cứng + toolchain NDK cho từng kiến trúc. Không dùng gì của termux-packages.

SCRATCH_APP_PACKAGE="${SCRATCH_APP_PACKAGE:-com.tgfn.scratch}"
SCRATCH_PREFIX="/data/data/${SCRATCH_APP_PACKAGE}/files/usr"
SCRATCH_HOME="/data/data/${SCRATCH_APP_PACKAGE}/files/home"
ANDROID_API="${ANDROID_API:-24}"
export SCRATCH_APP_PACKAGE SCRATCH_PREFIX SCRATCH_HOME ANDROID_API


# Sysroot NDK đã vá theo ndk-patches của Termux (grp.h/pwd.h/paths.h/stdio.h/stdlib.h/unistd.h...).
# Termux vá thẳng sysroot trong "standalone toolchain"; ở đây không đụng vào NDK gốc mà dựng một sysroot riêng:
#   usr/include = bản sao đã vá, usr/lib = cây symlink về NDK (riêng libgcc.a ghi lại như Termux), kèm wrapper clang.
# Bộ patch chọn theo phiên bản NDK: r30 -> ndk-patches/30, r23c -> ndk-patches/23c (hoặc SCRATCH_NDK_PATCHES=<thư mục>).
# SCRATCH_NDK_NOPATCH=1: dùng NDK nguyên bản (không khuyến khích; các gói dựa vào libandroid-support sẽ thiếu hàm).
prepare_ndk_overlay() {   # prepare_ndk_overlay <thư-mục-NDK>
  local ndk="$1" tc sys rev id pdir f d
  tc="$ndk/toolchains/llvm/prebuilt/linux-x86_64"
  sys="$tc/sysroot"
  if [ "${SCRATCH_NDK_NOPATCH:-0}" = 1 ]; then NDK_OVERLAY=""; SCRATCH_NDK_PATCHED=0; export SCRATCH_NDK_PATCHED; return 0; fi
  [ -d "$sys/usr/include" ] || die "không thấy $sys/usr/include"
  rev="$(sed -n 's/^Pkg.Revision *= *//p' "$ndk/source.properties" 2>/dev/null | head -n1)"
  [ -n "$rev" ] || die "thiếu $ndk/source.properties (không đọc được phiên bản NDK)"
  case "$rev" in 30.*) id=30 ;; 23.2.*) id=23c ;; *) id="" ;; esac
  pdir="${SCRATCH_NDK_PATCHES:-$ROOT/ndk-patches/$id}"
  if [ -z "${SCRATCH_NDK_PATCHES:-}" ] && [ -z "$id" ]; then
    die "NDK $rev chưa có bộ ndk-patches (có: r30, r23c). Dùng NDK r30, hoặc đặt SCRATCH_NDK_PATCHES=<thư mục patch>, hoặc SCRATCH_NDK_NOPATCH=1"
  fi
  [ -d "$pdir" ] || die "không thấy thư mục patch: $pdir"

  # Tên thư mục gồm mã băm của bộ patch + prefix/home: đổi patch hay prefix thì tự dựng lại sysroot.
  local h
  h="$( { cat "$pdir"/*.patch "$pdir/../libintl.h" "$pdir/../langinfo.h" 2>/dev/null; echo "$SCRATCH_PREFIX $SCRATCH_HOME"; } | sha256sum | cut -c1-10)"
  NDK_OVERLAY="$CACHE_DIR/ndk-overlay/${rev}-${id:-custom}-$h"
  if [ ! -f "$NDK_OVERLAY/.done" ]; then
    log "Dựng sysroot đã vá từ NDK $rev (patch: $pdir)"
    rm -rf "$NDK_OVERLAY"; mkdir -p "$NDK_OVERLAY/usr" "$NDK_OVERLAY/bin"
    cp -a "$sys/usr/include" "$NDK_OVERLAY/usr/include"
    cp -as "$sys/usr/lib" "$NDK_OVERLAY/usr/lib"
    ( cd "$NDK_OVERLAY"
      for f in "$pdir"/*.patch; do
        [ -f "$f" ] || continue
        echo "ndk-patch: $(basename "$f")" >&2
        subst < "$f" | patch --silent -p1 || die "ndk-patch lỗi: $f (NDK $rev không khớp bộ patch?)"
      done
      # libintl.h: gettext inline; langinfo.h: nl_langinfo inline
      for f in libintl.h langinfo.h; do
        if [ -f "$pdir/../$f" ]; then cp "$pdir/../$f" usr/include/; fi
      done
      # Rust cần libgcc.a -> libunwind (như Termux)
      for d in usr/lib/*; do
        [ -d "$d" ] || continue
        rm -f "$d/libgcc.a"
        echo 'INPUT(-lunwind)' > "$d/libgcc.a"
      done
    )
    touch "$NDK_OVERLAY/.done"
  fi
  SCRATCH_NDK_PATCHED=1; export SCRATCH_NDK_PATCHED NDK_OVERLAY
}

# Wrapper clang: gọi clang của NDK với --sysroot trỏ vào sysroot đã vá (CC phải là MỘT đường dẫn, vd. cho cargo linker).
make_clang_wrappers() {   # make_clang_wrappers <thư-mục-bin-NDK>
  local tcbin="$1" t w
  [ -n "${NDK_OVERLAY:-}" ] || return 0
  for t in clang clang++; do
    w="$NDK_OVERLAY/bin/${CLANG_TRIPLE}${ANDROID_API}-$t"
    printf '#!/bin/sh\nexec "%s" --sysroot="%s" "$@"\n' "$tcbin/${CLANG_TRIPLE}${ANDROID_API}-$t" "$NDK_OVERLAY" > "$w"
    chmod +x "$w"
  done
}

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
    prepare_ndk_overlay "$ndk"
    make_clang_wrappers "$tc"
    if [ -n "${NDK_OVERLAY:-}" ]; then
      CC="$NDK_OVERLAY/bin/${CLANG_TRIPLE}${ANDROID_API}-clang"
      CXX="$NDK_OVERLAY/bin/${CLANG_TRIPLE}${ANDROID_API}-clang++"
    else
      CC="$tc/${CLANG_TRIPLE}${ANDROID_API}-clang"
      CXX="$tc/${CLANG_TRIPLE}${ANDROID_API}-clang++"
    fi
    AR="$tc/llvm-ar" RANLIB="$tc/llvm-ranlib" NM="$tc/llvm-nm" STRIP="$tc/llvm-strip"
    OBJCOPY="$tc/llvm-objcopy" OBJDUMP="$tc/llvm-objdump" READELF="$tc/llvm-readelf" LD="$tc/ld.lld"
  fi

  CPPFLAGS="-I$DEPROOT/include"
  CFLAGS="-Os -fPIC"
  case "$ARCH" in
    arm)  CFLAGS="$CFLAGS -march=armv7-a -mfpu=neon -mfloat-abi=softfp -mthumb" ;;
    i686) CFLAGS="$CFLAGS -march=i686 -msse3 -mstackrealign -mfpmath=sse" ;;
  esac
  CXXFLAGS="$CFLAGS"
  # rpath cứng về prefix -> không cần LD_LIBRARY_PATH hay patchelf; page 16 KB cho Android mới.
  # Match Termux: do not retain libraries that are listed on the link command but unused.
  LDFLAGS="-L$DEPROOT/lib -Wl,--as-needed"
  if [ "$ARCH" = arm ]; then LDFLAGS="$LDFLAGS -march=armv7-a"; fi
  if [ "$ARCH" != host ]; then
    # Android NDK lld không cần --enable-new-dtags (GNU ld option).
    # Giữ RUNPATH để tìm thư viện trong prefix và căn trang 16 KB.
    LDFLAGS="$LDFLAGS -Wl,-rpath=$SCRATCH_PREFIX/lib -Wl,-z,max-page-size=16384"
  fi
  # aarch64: clang sinh lời gọi "outline atomics" (__aarch64_ldadd4_acq_rel, __aarch64_cas*...) nằm trong libclang_rt.builtins.
  # Khi libtool liên kết thư viện C++ (libzmq, libzimg...) nó bỏ builtins khỏi dòng liên kết, nên .so thiếu các hàm này và ffmpeg
  # báo "cannot locate symbol __aarch64_ldadd4_acq_rel". Như libzmq của Termux (LDFLAGS+=$($CC -print-libgcc-file-name)) nhưng áp cho mọi gói.
  if [ "$ARCH" = aarch64 ]; then
    local _rt
    if _rt=$("$CC" -print-libgcc-file-name 2>/dev/null) && [ -f "$_rt" ]; then
      LDFLAGS="$LDFLAGS $_rt"
    else
      warn "không tìm thấy libclang_rt.builtins cho aarch64 ($_rt): thư viện C++ dựng bằng libtool có thể thiếu __aarch64_* lúc chạy"
    fi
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
