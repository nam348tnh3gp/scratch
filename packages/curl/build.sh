# curl 8.23.0 (lệnh curl + libcurl) với OpenSSL; zlib dùng bản có sẵn trong sysroot NDK.
# Gọn hơn Termux: không HTTP/2-3 (nghttp2/ngtcp2), không libssh2/idn/psl. Chưa build thử.
PKG_HOMEPAGE=https://curl.se/
PKG_DESCRIPTION="Công cụ và thư viện truyền dữ liệu qua URL (HTTP, HTTPS, FTP...)"
PKG_LICENSE="MIT"
PKG_VERSION=8.23.0
PKG_REVISION=0
PKG_SRCURL="https://github.com/curl/curl/releases/download/curl-${PKG_VERSION//./_}/curl-${PKG_VERSION}.tar.xz"
PKG_SHA256=8dadd7d2536a314f982ad05a651b713f426bf7d02cc2c76cffb9796f2218e6c5
PKG_DEPENDS="openssl, ca-certificates"

PKG_CONFIGURE_ARGS=(
  --with-openssl --with-zlib
  --with-ca-bundle="$SCRATCH_PREFIX/etc/tls/cert.pem"
  --with-ca-path="$SCRATCH_PREFIX/etc/tls/certs"
  --without-nghttp2 --without-nghttp3 --without-ngtcp2 --without-libssh2
  --without-libidn2 --without-libpsl --without-brotli --without-zstd --without-librtmp
  --disable-ldap --disable-ldaps --disable-ares --disable-manual --disable-docs
  ac_cv_func_getpwuid=yes
)
# Termux: giữ libcurl không bị dlclose khi chương trình đang chạy.
LDFLAGS="$LDFLAGS -Wl,-z,nodelete"
export LDFLAGS
