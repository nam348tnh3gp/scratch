# libxml2 2.15.4 (cmake). Chỉ thư viện: không python/công cụ/lzma/icu. MIT. Chưa build thử.
PKG_HOMEPAGE=https://gitlab.gnome.org/GNOME/libxml2/-/wikis/home
PKG_DESCRIPTION="Thư viện phân tích XML"
PKG_LICENSE="MIT"
PKG_VERSION=2.15.4
PKG_REVISION=0
PKG_SRCURL="https://download.gnome.org/sources/libxml2/${PKG_VERSION%.*}/libxml2-${PKG_VERSION}.tar.xz"
PKG_SHA256=98087fd181d9070724f3fbc65c7377db03038eb92bd882374daff44940138821
PKG_DEPENDS="libiconv"

pkg_configure() {
  cmake_android "$SRC_DIR" -DBUILD_SHARED_LIBS=ON -DLIBXML2_WITH_PYTHON=OFF -DLIBXML2_WITH_PROGRAMS=OFF -DLIBXML2_WITH_TESTS=OFF \
    -DLIBXML2_WITH_LZMA=OFF -DLIBXML2_WITH_ICU=OFF -DLIBXML2_WITH_ZLIB=ON -DLIBXML2_WITH_HTTP=ON -DLIBXML2_WITH_ICONV=ON \
    -DIconv_INCLUDE_DIR="$DEPROOT/include" -DIconv_LIBRARY="$DEPROOT/lib/libiconv.so" -DIconv_IS_BUILT_IN=OFF
}
