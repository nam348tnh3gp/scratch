# GNU wget 1.25.0 với OpenSSL (HTTPS). Gọn hơn Termux: không IRI/idn2/pcre2/uuid. Chưa build thử.
# Nguồn là .tar.lz (giống Termux) nên máy build cần lzip. Patch tmpdir lấy từ Termux.
PKG_HOMEPAGE=https://www.gnu.org/software/wget/
PKG_DESCRIPTION="Tải file bằng HTTP, HTTPS và FTP"
PKG_LICENSE="GPL-3.0"
PKG_VERSION=1.25.0
PKG_REVISION=0
PKG_SRCURL="https://mirrors.kernel.org/gnu/wget/wget-${PKG_VERSION}.tar.lz"
PKG_SHA256=19225cc756b0a088fc81148dc6a40a0c8f329af7fd8483f1c7b2fe50f4e08a1f
PKG_DEPENDS="libandroid-support, openssl, ca-certificates"

PKG_CONFIGURE_ARGS=(
  --with-ssl=openssl --with-zlib
  --disable-iri --disable-pcre --disable-pcre2 --without-libpsl --without-libuuid --without-metalink
  ac_cv_func_getpass=yes
)
