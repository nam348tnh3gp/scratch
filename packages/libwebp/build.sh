# libwebp 1.6.0 theo Termux (2 patch: bỏ cpufeatures, pkg-config Requires). Bản gọn: chỉ thư viện (không cwebp/dwebp/gif2webp,
# vì cần libpng/jpeg/tiff/gif). Chưa build thử.
PKG_HOMEPAGE=https://github.com/webmproject/libwebp
PKG_DESCRIPTION="Thư viện mã hoá/giải mã ảnh WebP"
PKG_LICENSE="BSD-3-Clause"
PKG_VERSION=1.6.0
PKG_REVISION=0
PKG_SRCURL="https://github.com/webmproject/libwebp/archive/refs/tags/v${PKG_VERSION}.tar.gz"
PKG_SHA256=93a852c2b3efafee3723efd4636de855b46f9fe1efddd607e1f42f60fc8f2136
PKG_DEPENDS=""

pkg_configure() {
  cmake_android "$SRC_DIR" -DBUILD_SHARED_LIBS=ON -DWEBP_BUILD_VWEBP=OFF -DWEBP_BUILD_CWEBP=OFF -DWEBP_BUILD_DWEBP=OFF \
    -DWEBP_BUILD_GIF2WEBP=OFF -DWEBP_BUILD_IMG2WEBP=OFF -DWEBP_BUILD_ANIM_UTILS=OFF -DWEBP_BUILD_WEBPINFO=OFF \
    -DWEBP_BUILD_WEBPMUX=OFF -DWEBP_BUILD_EXTRAS=OFF -DWEBP_ENABLE_SWAP_16BIT_CSP=ON
}
