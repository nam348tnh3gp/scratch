# ncurses cho prefix com.tgfn.scratch. CHƯA build thử với NDK trong môi trường này — xem docs/build-pack.md.
PKG_HOMEPAGE=https://invisible-island.net/ncurses/
PKG_DESCRIPTION="Thư viện terminal (widec) và terminfo"
PKG_LICENSE="MIT"
PKG_VERSION=6.5
PKG_REVISION=0
PKG_SRCURL=mirror://gnu/ncurses/ncurses-${PKG_VERSION}.tar.gz
PKG_SHA256=136d91bc269a9a5785e5f9e980bc76ab57428f604ce3e5a5a90cebc767971cc6   # đối chiếu lại với bản .sig của GNU
PKG_DEPENDS=""

PKG_CONFIGURE_ARGS=(
  --enable-widec --enable-overwrite --with-shared --without-normal --without-debug
  --without-cxx-binding --without-ada --without-manpages --without-tests
  --with-termlib --enable-pc-files --disable-stripping
  --with-pkg-config-libdir="$SCRATCH_PREFIX/lib/pkgconfig"
  --with-default-terminfo-dir="$SCRATCH_PREFIX/share/terminfo"
  --with-terminfo-dirs="$SCRATCH_PREFIX/share/terminfo"
)

pkg_pre_configure() {
  # Cross-build: ncurses cần tic/infocmp CHẠY ĐƯỢC TRÊN MÁY BUILD để nạp terminfo (Ubuntu: apt install ncurses-bin).
  local tic infocmp
  tic="$(command -v tic)" || die "ncurses: cần 'tic' trên máy build (apt install ncurses-bin)"
  infocmp="$(command -v infocmp)" || die "ncurses: cần 'infocmp' trên máy build"
  PKG_CONFIGURE_ARGS+=(--with-build-cc=gcc --with-tic-path="$tic" --with-infocmp-path="$infocmp")
}

pkg_post_install() {
  # Tên không hậu tố "w" cho các gói khác (bash --with-curses, ...) tìm thấy.
  local pair
  (
    cd lib
    for pair in ncurses:ncursesw tinfo:tinfow curses:ncursesw form:formw menu:menuw panel:panelw; do
      ln -sf "lib${pair#*:}.so" "lib${pair%%:*}.so"
    done
  )
}
