# mpg123 1.33.7 theo Termux (thư viện libmpg123 + lệnh mpg123; âm thanh ra dạng dummy, không pulseaudio). Chưa build thử.
PKG_HOMEPAGE=https://mpg123.org/
PKG_DESCRIPTION="Thư viện giải mã MPEG Audio (mp3) mpg123"
PKG_LICENSE="LGPL-2.1"
PKG_VERSION=1.33.7
PKG_REVISION=0
PKG_SRCURL="https://downloads.sourceforge.net/sourceforge/mpg123/mpg123-${PKG_VERSION}.tar.bz2"
PKG_SHA256=31d0e35a4ca567ec9b5ebda6c3062bb4435d6d3eacd6ef0d95cadd7854dc03ee
PKG_DEPENDS=""
PKG_CONFIGURE_ARGS=(--disable-static --with-audio=dummy)
