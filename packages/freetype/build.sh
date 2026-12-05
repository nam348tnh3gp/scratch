# freetype 2.15.0 theo Termux (không harfbuzz để tránh vòng phụ thuộc; có brotli/bzip2/png). GPL-2.0 / FTL. Chưa build thử.
PKG_HOMEPAGE=https://www.freetype.org
PKG_DESCRIPTION="Bộ máy phông chữ phần mềm"
PKG_LICENSE="GPL-2.0"
PKG_VERSION=2.15.0
PKG_REVISION=0
PKG_SRCURL="https://downloads.sourceforge.net/freetype/freetype-${PKG_VERSION}.tar.xz"
PKG_SHA256=93cd47eb719c325107f2d3cf087d06299e944c3b48a40b55537302304dea1dd5
PKG_DEPENDS="brotli, libbz2, libpng"
PKG_CONFIGURE_ARGS=(--disable-static --with-harfbuzz=no --with-zlib=yes --with-bzip2=yes --with-png=yes --with-brotli=yes)
