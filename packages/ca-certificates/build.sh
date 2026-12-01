# ca-certificates — bó CA của Mozilla (curl.se/ca) theo công thức Termux; đặt ở etc/tls/cert.pem
# (đường dẫn mặc định của openssl/curl/wget trong prefix này). Chưa build thử.
PKG_HOMEPAGE=https://curl.se/docs/caextract.html
PKG_DESCRIPTION="Common CA certificates"
PKG_LICENSE="MPL-2.0"
PKG_VERSION=2026.11.05
PKG_REVISION=1
PKG_SRCURL="https://curl.se/ca/cacert-${PKG_VERSION//./-}.pem"
PKG_SHA256=427c064216761a1e72a8b30f0d954d08cb6e4435a82091fb865afd20c8497285
PKG_DEPENDS=""
PKG_SKIP_EXTRACT=1

pkg_configure() { :; }
pkg_make() { :; }
pkg_make_install() {
  local d="$STAGE$SCRATCH_PREFIX/etc/tls"
  mkdir -p "$d/certs"
  install -m644 "$SRC_ARCHIVE" "$d/cert.pem"
}
