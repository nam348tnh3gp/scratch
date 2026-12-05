# Little CMS 2.20 theo Termux (chỉ thư viện, không công cụ cần jpeg/tiff). MIT. Chưa build thử.
PKG_HOMEPAGE=http://www.littlecms.com/
PKG_DESCRIPTION="Thư viện quản lý màu"
PKG_LICENSE="MIT"
PKG_VERSION=2.20
PKG_REVISION=0
PKG_SRCURL="https://github.com/mm2/Little-CMS/archive/refs/tags/lcms${PKG_VERSION}.tar.gz"
PKG_SHA256=49908a4492fe7fc886517d636474bd953ebe698d38ecd3ee5862dfa308dd43ae
PKG_DEPENDS=""
PKG_CONFIGURE_ARGS=(--disable-static --without-jpeg --without-tiff --without-fastfloat)
