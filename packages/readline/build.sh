# readline 8.3.6 — theo công thức Termux (đã bỏ phụ thuộc libandroid-support). Chưa build thử với NDK thật.
PKG_HOMEPAGE=https://tiswww.case.edu/php/chet/readline/rltop.html
PKG_DESCRIPTION="Thư viện soạn thảo dòng lệnh"
PKG_LICENSE="GPL-3.0"
_MAIN=8.3
_PATCHLEVEL=6
PKG_VERSION="$_MAIN.$_PATCHLEVEL"
PKG_REVISION=0
PKG_SRCURL="https://mirrors.kernel.org/gnu/readline/readline-$_MAIN.tar.gz"
PKG_SHA256=fe5383204467828cd495ee8d1d3c037a7eba1389c22bc6a041f627976f9061cc
PKG_DEPENDS="libandroid-support, ncurses"
PKG_BUILD_IN_SRC=1
PKG_CONFIGURE_ARGS=(--with-curses --enable-multibyte bash_cv_wcwidth_broken=no)
CFLAGS="$CFLAGS -fexceptions"
export CFLAGS

pkg_fetch_extra() {
  _PATCH_FILES=()
  local i n
  for ((i = 1; i <= _PATCHLEVEL; i++)); do
    n=$(printf 'readline%s-%03d' "${_MAIN//./}" "$i")
    fetch_verified "https://mirrors.kernel.org/gnu/readline/readline-$_MAIN-patches/$n" "$n"
    _PATCH_FILES+=("$FETCHED")
  done
}

pkg_patch() {
  local p
  for p in "${_PATCH_FILES[@]}"; do patch -p0 --batch -s < "$p" || die "patch upstream lỗi: $p"; done
}

pkg_make() { make -j"$JOBS" SHLIB_LIBS=-lncursesw; }

pkg_post_install() {
  mkdir -p lib/pkgconfig etc
  cp "$SRC_DIR/readline.pc" lib/pkgconfig/
  cp "$PKG_DIR/inputrc" etc/inputrc
}
