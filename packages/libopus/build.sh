# libopus 1.6.1 theo Termux. Chưa build thử.
PKG_HOMEPAGE=https://www.opus-codec.org/
PKG_DESCRIPTION="Codec âm thanh Opus (bản tham chiếu)"
PKG_LICENSE="BSD-3-Clause"
PKG_VERSION=1.6.1
PKG_REVISION=0
PKG_SRCURL="https://downloads.xiph.org/releases/opus/opus-${PKG_VERSION}.tar.gz"
PKG_SHA256=6ffcb593207be92584df15b32466ed64bbec99109f007c82205f0194572411a1
PKG_DEPENDS=""
PKG_CONFIGURE_ARGS=(--disable-extra-programs --disable-doc)
