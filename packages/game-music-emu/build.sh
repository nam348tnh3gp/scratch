# game-music-emu 0.6.6 theo Termux (patch: bỏ gme_player/SDL2). LGPL-2.1. Chưa build thử.
PKG_HOMEPAGE=https://github.com/libgme/game-music-emu
PKG_DESCRIPTION="Bộ giả lập nhạc game"
PKG_LICENSE="LGPL-2.1"
PKG_VERSION=0.6.6
PKG_REVISION=0
PKG_SRCURL="https://github.com/libgme/game-music-emu/archive/refs/tags/${PKG_VERSION}.tar.gz"
PKG_SHA256=26cc300d0259b694fa228502a51e5cda9c9897d6a82389fb93ce7a261511708d
PKG_DEPENDS=""

pkg_configure() { cmake_android "$SRC_DIR" -DBUILD_SHARED_LIBS=ON -DGME_YM2612_EMU=Nuked -DENABLE_UBSAN=OFF; }
