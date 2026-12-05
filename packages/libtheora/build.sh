# libtheora 1.2.0 theo Termux (arm: tắt asm vì lỗi R_ARM_ABS32). Chưa build thử.
PKG_HOMEPAGE=https://www.theora.org/
PKG_DESCRIPTION="Codec video mở Theora của Xiph.org"
PKG_LICENSE="BSD-3-Clause"
PKG_VERSION=1.2.0
PKG_REVISION=0
PKG_SRCURL="https://downloads.xiph.org/releases/theora/libtheora-${PKG_VERSION}.tar.gz"
PKG_SHA256=279327339903b544c28a92aeada7d0dcfd0397b59c2f368cc698ac56f515906e
PKG_DEPENDS="libogg, libvorbis"
PKG_CONFIGURE_ARGS=(--disable-examples --disable-spec --disable-doc --disable-encode-examples)
if [ "${ARCH:-}" = arm ]; then PKG_CONFIGURE_ARGS+=(--disable-asm); fi
