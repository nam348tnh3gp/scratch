# ncurses — snapshot 6.5.20250830 và cấu hình theo công thức Termux. Chưa build thử với NDK thật.
PKG_HOMEPAGE=https://invisible-island.net/ncurses/
PKG_DESCRIPTION="Thư viện giao diện terminal (widec) và terminfo"
PKG_LICENSE="MIT"
_SNAPSHOT_COMMIT=5f58399b2de47ed14bdfe3a0cb149293b27893d5
PKG_VERSION=6.5.20250830
PKG_REVISION=0
PKG_SRCURL="https://github.com/ThomasDickey/ncurses-snapshots/archive/${_SNAPSHOT_COMMIT}.tar.gz"
PKG_SHA256=28cd102efe6a2610e830cc79cf270da6ff0427b2022900a9a36d2761522f9576
PKG_DEPENDS=""

PKG_CONFIGURE_ARGS=(
  ac_cv_header_locale_h=no am_cv_langinfo_codeset=no
  --disable-opaque-panel --disable-stripping --enable-const --enable-ext-colors --enable-ext-mouse
  --enable-overwrite --enable-pc-files --enable-termcap --enable-widec
  --without-ada --without-cxx-binding --without-debug --without-tests --without-manpages
  --with-normal --with-static --with-shared
  --with-pkg-config-libdir="$SCRATCH_PREFIX/lib/pkgconfig"
  --with-termpath="$SCRATCH_PREFIX/etc/termcap:$SCRATCH_PREFIX/share/misc/termcap"
  --with-default-terminfo-dir="$SCRATCH_PREFIX/share/terminfo"
  --with-terminfo-dirs="$SCRATCH_PREFIX/share/terminfo"
)

pkg_pre_configure() {
  # Kiểm tra đúng snapshot (như Termux): VERSION = "... 6 5 20250830"
  local v; v="$(cut -f 2 VERSION).$(cut -f 3 VERSION)"
  [ "$v" = "$PKG_VERSION" ] || die "ncurses: snapshot là $v, công thức khai báo $PKG_VERSION"
  # Cross-build: cần tic/infocmp chạy được trên máy build (Ubuntu: apt install ncurses-bin).
  local tic infocmp
  tic="$(command -v tic)" || die "ncurses: cần 'tic' trên máy build (apt install ncurses-bin)"
  infocmp="$(command -v infocmp)" || die "ncurses: cần 'infocmp' trên máy build"
  PKG_CONFIGURE_ARGS+=(--with-build-cc=gcc --with-tic-path="$tic" --with-infocmp-path="$infocmp")
}

pkg_post_install() {
  local v=6.5 lib name d c
  (
    cd lib
    for lib in form menu ncurses panel; do
      ln -sf "lib${lib}w.so.$v" "lib${lib}.so.$v"
      ln -sf "lib${lib}w.so.$v" "lib${lib}.so.${v%%.*}"
      ln -sf "lib${lib}w.so.$v" "lib${lib}.so"
      ln -sf "lib${lib}w.a" "lib${lib}.a"
      (cd pkgconfig && ln -sf "${lib}w.pc" "$lib.pc")
    done
    for lib in curses termcap tic tinfo; do   # tên cũ, trỏ về libncursesw
      ln -sf "libncursesw.so.$v" "lib${lib}.so.$v"
      ln -sf "libncursesw.so.$v" "lib${lib}.so.${v%%.*}"
      ln -sf "libncursesw.so.$v" "lib${lib}.so"
      ln -sf libncursesw.a "lib${lib}.a"
      (cd pkgconfig && ln -sf ncursesw.pc "$lib.pc")
    done
  )
  # Một số gói tìm header trong include/ncurses{,w}/
  (
    cd include
    rm -rf ncurses ncursesw; mkdir ncurses ncursesw
    for d in ncurses ncursesw; do
      for c in curses.h eti.h form.h menu.h ncurses_dll.h ncurses.h panel.h termcap.h term_entry.h term.h unctrl.h; do
        ln -s "../$c" "$d/$c"
      done
    done
  )
  # Rút gọn terminfo như Termux: chỉ giữ các terminal thông dụng.
  mv share/terminfo "$WORK/full-terminfo"
  for name in ansi dtterm dumb eterm-color gnome gnome-256color nsterm linux putty putty-256color \
              rxvt rxvt-256color screen screen2 screen-256color st st-256color tmux tmux-256color \
              vt52 vt100 vt102 xterm xterm-color xterm-new xterm-16color xterm-256color xterm+256color \
              alacritty alacritty+common alacritty-direct foot foot+base foot-direct kitty kitty+common kitty-direct; do
    d="${name:0:1}"
    if [ -e "$WORK/full-terminfo/$d/$name" ]; then
      mkdir -p "share/terminfo/$d"; cp -L "$WORK/full-terminfo/$d/$name" "share/terminfo/$d/"
    fi
  done
}
