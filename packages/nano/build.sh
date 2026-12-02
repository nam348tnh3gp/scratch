# nano 9.3 theo công thức Termux (bỏ libmagic và libandroid-support). Chưa build thử.
# Patch src-files.c của Termux đổi /bin/sh và /tmp sang prefix.
PKG_HOMEPAGE=https://www.nano-editor.org/
PKG_DESCRIPTION="Trình soạn thảo văn bản nhỏ gọn"
PKG_LICENSE="GPL-3.0"
PKG_VERSION=9.3
PKG_REVISION=0
PKG_SRCURL="https://nano-editor.org/dist/latest/nano-$PKG_VERSION.tar.xz"
PKG_SHA256=a9affc52c9596ee0682bcdd4ceb3c0b235eb221d83d733dfd9b0dff45897cb0d
PKG_DEPENDS="libandroid-support, ncurses"

PKG_CONFIGURE_ARGS=(
  ac_cv_header_glob_h=no ac_cv_header_pwd_h=no gl_cv_func_strcasecmp_works=yes
  --enable-utf8 --with-wordbounds --disable-libmagic
)

pkg_post_install() {
  rm -f bin/rnano share/man/man1/rnano.1
  rm -rf share/nano/man-html
  mkdir -p etc
  echo "include \"$SCRATCH_PREFIX/share/nano/*nanorc\"" > etc/nanorc
}
