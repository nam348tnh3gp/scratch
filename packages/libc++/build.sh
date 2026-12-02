# libc++_shared.so của NDK (C++ runtime dùng chung cho clang/libLLVM và chương trình C++ biên dịch trên máy).
# Lấy thẳng từ NDK (như Termux): không có mã nguồn riêng. Chưa build thử.
PKG_HOMEPAGE=https://libcxx.llvm.org/
PKG_DESCRIPTION="Thư viện chuẩn C++ (libc++_shared từ NDK)"
PKG_LICENSE="Apache-2.0 WITH LLVM-exception"
PKG_VERSION=1
PKG_REVISION=0
PKG_DEPENDS=""
PKG_NO_SOURCE=1

pkg_patch() { :; }
pkg_configure() { :; }
pkg_make() { :; }

pkg_make_install() {
  local ndk="${ANDROID_NDK_HOME:-${ANDROID_NDK_ROOT:-}}" so
  so="$ndk/toolchains/llvm/prebuilt/linux-x86_64/sysroot/usr/lib/$HOST_TRIPLE/libc++_shared.so"
  [ -f "$so" ] || die "libc++: không thấy $so"
  install -Dm755 "$so" "$STAGE$SCRATCH_PREFIX/lib/libc++_shared.so"
}
