# openssl 3.6.5 — theo công thức Termux (không zlib: no-comp; không có add-trusted-certificate). Chưa build thử.
# Cần perl trên máy build. Hai patch (Configurations-15-android.conf, include-crypto-rand.h) lấy từ Termux.
PKG_HOMEPAGE=https://www.openssl.org/
PKG_DESCRIPTION="Thư viện SSL/TLS và mật mã, kèm lệnh openssl"
PKG_LICENSE="Apache-2.0"
PKG_VERSION=3.6.5
PKG_REVISION=0
PKG_SRCURL="https://github.com/openssl/openssl/releases/download/openssl-$PKG_VERSION/openssl-$PKG_VERSION.tar.gz"
PKG_SHA256=a2157c2830efdec3788939b00c9b0638306d3f0bbb76dc4832ee503bb397df98
PKG_DEPENDS="ca-certificates"
PKG_BUILD_IN_SRC=1

pkg_configure() {
  local plat
  case "$ARCH" in
    aarch64) plat=android-arm64 ;;
    arm) plat=android-arm ;;
    i686) plat=android-x86 ;;
    x86_64) plat=android-x86_64 ;;
    host) plat=linux-generic64 ;;
    *) die "openssl: kiến trúc không hỗ trợ: $ARCH" ;;
  esac
  # x86_64: asm SM3/SM4 của OpenSSL 3.6 dùng lệnh AVX mới (vsm3rnds2, vsm4key4...) mà assembler của NDK r26d chưa biết
  # -> "invalid instruction mnemonic". Tắt hai thuật toán TQ này cho x86_64 (curl/wget/nano không dùng).
  local extra=()
  [ "$ARCH" != x86_64 ] || extra=(no-sm3 no-sm4)

  # Configure đọc CC/AR/RANLIB/CFLAGS/LDFLAGS từ môi trường (đã đặt bởi setup_arch).
  CFLAGS="$CFLAGS -DNO_SYSLOG" ./Configure "$plat" \
    --prefix="$SCRATCH_PREFIX" --openssldir="$SCRATCH_PREFIX/etc/tls" \
    shared no-comp no-ssl no-hw no-srp no-tests enable-tls1_3 "${extra[@]}" \
    || die "openssl: Configure thất bại"
}

pkg_make() { make -j"$JOBS" all; }

pkg_make_install() {
  make -j1 install_sw DESTDIR="$STAGE"
}

pkg_post_install() {
  mkdir -p etc/tls
  cp "$SRC_DIR/apps/openssl.cnf" etc/tls/openssl.cnf
  rm -f bin/c_rehash
  rm -rf etc/ssl/misc
}
