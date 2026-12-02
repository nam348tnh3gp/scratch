# libuv 1.53.0 theo Termux (autotools, PLATFORM=android, 2 patch Android: không statx/FICLONE, không io_uring).
# Tách thành gói riêng để cmake dùng bản này (CMAKE_USE_SYSTEM_LIBUV) thay vì libuv đi kèm nguồn cmake: bản đi kèm
# gọi posix_spawn*/pthread_setaffinity_np mà NDK API 24 không khai báo -> lỗi biên dịch. Chưa build thử.
PKG_HOMEPAGE=https://libuv.org
PKG_DESCRIPTION="Thư viện I/O bất đồng bộ"
PKG_LICENSE="MIT, BSD-2-Clause, ISC, BSD-3-Clause"
PKG_VERSION=1.53.0
PKG_REVISION=0
PKG_SRCURL="https://dist.libuv.org/dist/v${PKG_VERSION}/libuv-v${PKG_VERSION}.tar.gz"
PKG_SHA256=cb0d6dd2128d5a95bd242c6cc982a24fe608fa93da57b6b4ec763b0018c53e64
PKG_DEPENDS="libandroid-spawn"
PKG_BUILD_IN_SRC=1

# Đặt ở mức công thức (không phải trong hook): pkg_pre_configure chạy trong subshell riêng nên biến export ở đó mất.
export PLATFORM=android
LDFLAGS="${LDFLAGS:-} -landroid-spawn"; export LDFLAGS

pkg_pre_configure() { sh autogen.sh || die "libuv: autogen.sh thất bại (cần autoconf, automake, libtool)"; }
