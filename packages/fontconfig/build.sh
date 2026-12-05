# fontconfig 2.18.4 theo Termux (patch fcatomic: dùng mkdir thay link). Phông mặc định: /system/fonts; thêm $PREFIX/share/fonts.
# Cần gperf + autoreconf + gettext trên máy build. MIT. Chưa build thử.
PKG_HOMEPAGE=https://www.freedesktop.org/wiki/Software/fontconfig/
PKG_DESCRIPTION="Thư viện cấu hình và truy cập phông chữ"
PKG_LICENSE="MIT"
PKG_VERSION=2.18.4
PKG_REVISION=0
PKG_SRCURL="https://gitlab.freedesktop.org/fontconfig/fontconfig/-/archive/$PKG_VERSION/fontconfig-$PKG_VERSION.tar.gz"
PKG_SHA256=cecf4125622ed674d5630b6deaeff43e3695afe197bdcc560363a1820d858112
PKG_DEPENDS="freetype, libexpat"
PKG_CONFIGURE_ARGS=(--disable-static --enable-libxml2=no --enable-iconv=no --disable-docs
  --with-default-fonts=/system/fonts "--with-add-fonts=$SCRATCH_PREFIX/share/fonts")
export ac_cv_va_copy=C99

pkg_pre_configure() { command -v gperf >/dev/null || die "fontconfig: cần gperf trên máy build"; autoreconf -fi || die "fontconfig: autoreconf thất bại"; }
