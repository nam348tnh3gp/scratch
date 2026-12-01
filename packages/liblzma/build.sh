# liblzma (xz 5.8.4) theo Termux; patch configure.patch cho SONAME có số phiên bản. Chưa build thử.
PKG_HOMEPAGE=https://tukaani.org/xz/
PKG_DESCRIPTION="Thư viện nén XZ/LZMA và lệnh xz"
PKG_LICENSE="LGPL-2.1, GPL-2.0, GPL-3.0"
PKG_VERSION=5.8.4
PKG_REVISION=0
PKG_SRCURL="https://github.com/tukaani-project/xz/releases/download/v$PKG_VERSION/xz-$PKG_VERSION.tar.xz"
PKG_SHA256=4ce24038fd4221e0d13bc1a2de7a4db56e90b92b3bf75321f6c14be73f65de4b
PKG_DEPENDS=""
PKG_CONFIGURE_ARGS=(--enable-sandbox=no)
