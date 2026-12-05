# lame 4.0 (libmp3lame) theo Termux. Chỉ thư viện mã hoá: --disable-frontend --disable-decoder (bỏ lame CLI và mpg123).
# Chưa build thử.
PKG_HOMEPAGE=https://lame.sourceforge.io/
PKG_DESCRIPTION="Bộ mã hoá MP3 (thư viện libmp3lame)"
PKG_LICENSE="LGPL-2.0"
PKG_VERSION=4.0
PKG_REVISION=0
PKG_SRCURL="https://downloads.sourceforge.net/project/lame/lame/${PKG_VERSION}/lame-${PKG_VERSION}.tar.gz"
PKG_SHA256=3df5124d5ad3a98312ffd7ba6a9b36230e4f8a3e66d3ce0f425e336c32d216eb
PKG_DEPENDS=""
PKG_CONFIGURE_ARGS=(--disable-frontend --disable-decoder --disable-gtktest)
LDFLAGS="${LDFLAGS:-} -Wl,-undefined-version"; export LDFLAGS   # version script nhắc symbol lame_init_old không tồn tại

pkg_post_install() {   # cwd = $STAGE$SCRATCH_PREFIX
  mkdir -p lib/pkgconfig
  cat > lib/pkgconfig/lame.pc <<PC
prefix=$SCRATCH_PREFIX
exec_prefix=\${prefix}
libdir=\${exec_prefix}/lib
includedir=\${prefix}/include

Name: lame
Description: MP3 encoding library
Requires:
Version: $PKG_VERSION
Libs: -L\${libdir} -lmp3lame
Cflags: -I\${includedir}
PC
  ln -sf libmp3lame.so lib/libmp3lame.so.0
}
