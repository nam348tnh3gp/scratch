# libexpat 2.11.0 theo Termux. Chưa build thử.
PKG_HOMEPAGE=https://libexpat.github.io/
PKG_DESCRIPTION="Thư viện phân tích XML"
PKG_LICENSE="MIT"
PKG_VERSION=2.11.0
PKG_REVISION=0
PKG_SRCURL="https://github.com/libexpat/libexpat/releases/download/R_${PKG_VERSION//./_}/expat-$PKG_VERSION.tar.bz2"
PKG_SHA256=e4fad0deffe151dbb4ba23226211a4c607765bebfbe02772db3644a928482777
PKG_DEPENDS=""
PKG_CONFIGURE_ARGS=(--without-xmlwf --without-docbook)

# libtool coi Android là "không hỗ trợ thư viện có số phiên bản"; đổi nhãn để có SONAME libexpat.so.1 (như Termux).
pkg_pre_configure() { sed_checked configure -e 's/^\(linux\*android\)\*)/\1-noscratch)/'; }
