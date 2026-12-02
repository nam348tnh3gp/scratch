# GNU make 4.4.1 theo công thức Termux (không guile, không libelf/iconv). Chưa build thử.
PKG_HOMEPAGE=https://www.gnu.org/software/make/
PKG_DESCRIPTION="Công cụ điều khiển việc sinh file từ mã nguồn (GNU make)"
PKG_LICENSE="GPL-3.0"
PKG_VERSION=4.4.1
PKG_REVISION=1
PKG_SRCURL="https://mirrors.kernel.org/gnu/make/make-$PKG_VERSION.tar.gz"
PKG_SHA256=dd16fb1d67bfab79a72f5e8390735c49e3e8e70b4945a15ab1f81ddb78658fb3
PKG_DEPENDS="bash"   # make gọi $PREFIX/bin/sh, do bash cung cấp

PKG_CONFIGURE_ARGS=(--without-guile ac_cv_lib_elf_elf_begin=no am_cv_func_iconv=no)
# make trên arm bị treo (Termux #2983)
if [ "$ARCH" = arm ]; then PKG_CONFIGURE_ARGS+=(ac_cv_func_pselect=no); fi

pkg_patch() {   # shell mặc định của make: /bin/sh không có trên Android -> sh trong prefix
  sed_checked src/job.c -e "s|default_shell = \"/bin/sh\"|default_shell = \"$SCRATCH_PREFIX/bin/sh\"|"
}

pkg_make_install() { make -j1 install DESTDIR="$STAGE"; }
