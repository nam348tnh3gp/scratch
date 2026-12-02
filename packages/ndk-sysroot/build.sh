# Header + crt + thư viện nền của NDK để biên dịch C/C++ trên máy (như gói ndk-sysroot của Termux).
# Header lấy từ sysroot ĐÃ VÁ bằng ndk-patches (NDK_OVERLAY) nên khớp với các gói build cùng toolchain.
# Chưa build thử.
PKG_HOMEPAGE=https://developer.android.com/ndk
PKG_DESCRIPTION="Header và thư viện hệ thống của Android NDK dùng để biên dịch C/C++"
PKG_LICENSE="NCSA"
PKG_VERSION=1
PKG_REVISION=0
PKG_DEPENDS=""
PKG_NO_SOURCE=1

pkg_patch() { :; }
pkg_configure() { :; }
pkg_make() { :; }

pkg_make_install() {
  local ndk="${ANDROID_NDK_HOME:-${ANDROID_NDK_ROOT:-}}" tc sys inc lib narch f d
  [ -n "${NDK_OVERLAY:-}" ] && [ -d "$NDK_OVERLAY/usr/include" ] || die "ndk-sysroot: cần sysroot đã vá (NDK_OVERLAY); đừng đặt SCRATCH_NDK_NOPATCH=1"
  tc="$ndk/toolchains/llvm/prebuilt/linux-x86_64"
  sys="$tc/sysroot/usr/lib/$HOST_TRIPLE"
  inc="$STAGE$SCRATCH_PREFIX/include"; lib="$STAGE$SCRATCH_PREFIX/lib"
  mkdir -p "$inc" "$lib"

  cp -a "$NDK_OVERLAY/usr/include/." "$inc/"
  find "$inc" -name '*.orig' -delete
  # libc++ của NDK dùng `#include <version>`; trong prefix cần nháy kép để không bị header hệ thống che
  grep -lrw "$inc/c++/v1" -e 'include <version>' 2>/dev/null | xargs -r -n1 sed -i 's/include <version>/include "version"/g'
  # Những header này do gói riêng (zlib, ncurses...) hoặc libandroid-support cung cấp (danh sách như Termux)
  ( cd "$inc" && rm -rf EGL GLES GLES2 GLES3 KHR/khrplatform.h execinfo.h glob.h iconv.h spawn.h \
      sys/capability.h sys/sem.h sys/shm.h unicode vk_video vulkan zconf.h zlib.h )

  cp -L "$sys/$ANDROID_API"/*.o "$lib/"
  for f in libcompiler_rt-extras.a libc++experimental.a; do
    if [ -f "$sys/$f" ]; then cp -L "$sys/$f" "$lib/"; fi
  done
  narch="$ARCH"; [ "$ARCH" = i686 ] && narch=i386
  for f in libatomic.a libunwind.a; do
    d=$(ls -d "$tc"/lib/clang/*/lib/linux/"$narch" 2>/dev/null | head -n1)
    [ -n "$d" ] && [ -f "$d/$f" ] || die "ndk-sysroot: không thấy $f trong NDK ($narch)"
    cp -L "$d/$f" "$lib/"
  done
  # librt/libpthread/libutil nằm trong libc trên Android
  for f in librt.so libpthread.so libutil.so; do echo 'INPUT(-lc)' > "$lib/$f"; done
}
