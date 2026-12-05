# harfbuzz 15.2.0 theo Termux (meson, 1 patch). Bản gọn: freetype có; KHÔNG glib/gobject/cairo/icu/graphite/introspection/công cụ.
# libstdc++ tĩnh. MIT. Chưa build thử.
PKG_HOMEPAGE=https://www.freedesktop.org/wiki/Software/HarfBuzz/
PKG_DESCRIPTION="Bộ máy định dạng văn bản OpenType"
PKG_LICENSE="MIT"
PKG_VERSION=15.2.0
PKG_REVISION=0
PKG_SRCURL="https://github.com/harfbuzz/harfbuzz/archive/refs/tags/${PKG_VERSION}.tar.gz"
PKG_SHA256=4e0a74d85b38a5ade5e4556e00d07fbfb9fa6b0ef24816949d46518fea89e2df
PKG_DEPENDS="freetype"

pkg_patch() { [ -f CMakeLists.txt ] && mv CMakeLists.txt CMakeLists.txt.unused; true; }
pkg_configure() {
  meson_android "$SRC_DIR" -Dcpp_std=c++17 -Ddocs=disabled -Dtests=disabled -Dintrospection=disabled -Dgobject=disabled \
    -Dglib=disabled -Dcairo=disabled -Dicu=disabled -Dgraphite=disabled -Dfreetype=enabled -Dutilities=disabled
}
pkg_make() { meson_make; }
pkg_make_install() { meson_install; }
