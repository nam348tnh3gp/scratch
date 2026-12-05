# libbluray 1.5.1 theo Termux (meson, -Dbdj_jar=disabled: không Java). Bỏ công cụ/docs. LGPL-2.1. Chưa build thử.
PKG_HOMEPAGE=https://code.videolan.org/videolan/libbluray/
PKG_DESCRIPTION="Thư viện phát đĩa Blu-ray"
PKG_LICENSE="LGPL-2.1"
PKG_VERSION=1.5.1
PKG_REVISION=0
PKG_SRCURL="https://code.videolan.org/videolan/libbluray/-/archive/${PKG_VERSION}/libbluray-${PKG_VERSION}.tar.gz"
PKG_SHA256=ee46f99adc591d18a9485b404cb04be6ba6fcde5bd45590ea94d0c1432d448c9
PKG_DEPENDS="fontconfig, freetype, libudfread, libxml2"

pkg_configure() { unset JDK_HOME; meson_android "$SRC_DIR" -Dbdj_jar=disabled -Denable_tools=false -Denable_docs=false -Denable_devtools=false; }
pkg_make() { meson_make; }
pkg_make_install() { meson_install; }
