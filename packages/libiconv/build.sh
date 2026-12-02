# GNU libiconv 1.19.1 theo công thức Termux (--enable-extra-encodings). NDK API 24 không có iconv trong libc
# (ndk-sysroot bỏ iconv.h của NDK), nên gói cần iconv (libarchive trong cmake...) dùng libiconv này. Chưa build thử.
PKG_HOMEPAGE=https://www.gnu.org/software/libiconv/
PKG_DESCRIPTION="Thư viện chuyển đổi bảng mã iconv() của GNU"
PKG_LICENSE="LGPL-2.1, GPL-3.0"
PKG_VERSION=1.19.1
PKG_REVISION=0
PKG_SRCURL="https://mirrors.kernel.org/gnu/libiconv/libiconv-$PKG_VERSION.tar.gz"
PKG_SHA256=9a06844846d664d7122161700c10a64480d7c7bcead3091925a785b38c91edab
PKG_DEPENDS=""
PKG_CONFIGURE_ARGS=(--enable-extra-encodings)
