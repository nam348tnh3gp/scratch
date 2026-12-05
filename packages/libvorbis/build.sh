# libvorbis 1.3.7 theo Termux (2 patch: bỏ -mno-ieee-fp của clang, -lm cho libvorbisfile). Chưa build thử.
PKG_HOMEPAGE=https://xiph.org/vorbis/
PKG_DESCRIPTION="Thư viện âm thanh Ogg Vorbis"
PKG_LICENSE="BSD-3-Clause"
PKG_VERSION=1.3.7
PKG_REVISION=0
PKG_SRCURL="https://downloads.xiph.org/releases/vorbis/libvorbis-${PKG_VERSION}.tar.xz"
PKG_SHA256=b33cc4934322bcbf6efcbacf49e3ca01aadbea4114ec9589d1b1e9d20f72954b
PKG_DEPENDS="libogg"
PKG_CONFIGURE_ARGS=()
