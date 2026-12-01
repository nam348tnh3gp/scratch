# neofetch 7.1.0 — theo công thức Termux (packages/neofetch). Chỉ là script bash, không biên dịch gì.
# Phụ thuộc bash; patch 0001 (lấy từ Termux) sửa lỗi cắt cột trên bash >= 5.2.
PKG_HOMEPAGE=https://github.com/dylanaraps/neofetch
PKG_DESCRIPTION="Simple system information script"
PKG_LICENSE="MIT"
PKG_VERSION=7.1.0
PKG_REVISION=1
PKG_SRCURL="https://github.com/dylanaraps/neofetch/archive/refs/tags/$PKG_VERSION/neofetch-$PKG_VERSION.tar.gz"
PKG_SHA256=58a95e6b714e41efc804eca389a223309169b2def35e57fa934482a6b47c27e7
PKG_DEPENDS="bash"
PKG_BUILD_IN_SRC=1

# Không có bước configure/make; tự cài file để không phụ thuộc Makefile của upstream (PREFIX mặc định /usr).
pkg_configure() { :; }
pkg_make() { :; }
pkg_make_install() {
  local r="$STAGE$SCRATCH_PREFIX"
  install -Dm755 neofetch "$r/bin/neofetch"
  [ -f neofetch.1 ] && install -Dm644 neofetch.1 "$r/share/man/man1/neofetch.1"
  return 0
}
