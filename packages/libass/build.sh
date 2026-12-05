# libass 0.17.5 theo Termux (ac_cv_prog_nasm_check=no: không dùng asm nasm). Cần libiconv vì bionic API 24 không có iconv.
# Không libunibreak. ISC. Chưa build thử.
PKG_HOMEPAGE=https://github.com/libass/libass
PKG_DESCRIPTION="Thư viện hiển thị phụ đề SSA/ASS"
PKG_LICENSE="ISC"
PKG_VERSION=0.17.5
PKG_REVISION=0
PKG_SRCURL="https://github.com/libass/libass/releases/download/$PKG_VERSION/libass-$PKG_VERSION.tar.xz"
PKG_SHA256=2dca25c0e0c837ddf00b52011b3f82cac1e4ddd3ad018227806b0c2288864acc
PKG_DEPENDS="fontconfig, freetype, fribidi, harfbuzz, libiconv"
PKG_CONFIGURE_ARGS=(--disable-static ac_cv_prog_nasm_check=no)
