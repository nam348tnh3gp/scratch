# Python 3.14.10 — theo công thức Termux, rút gọn: CHƯA CÓ _sqlite3, _zstd, gdbm, tkinter, pip (ensurepip).
# Patch 0001-0010 lấy từ Termux (đổi prefix); 0011 là hardcode-android-api-level (API 24).
# Máy build cần python3.14 (workflow dùng actions/setup-python), autoconf, autoconf-archive, automake, libtool, pkg-config.
# multiprocessing dùng libandroid-posix-semaphore. Chưa build thử: cross-compile CPython hay lỗi vòng đầu.
PKG_HOMEPAGE=https://python.org/
PKG_DESCRIPTION="Ngôn ngữ lập trình Python 3"
PKG_LICENSE="PSF-2.0"
_MAJOR=3.14
PKG_VERSION=3.14.10
PKG_REVISION=0
PKG_SRCURL="https://www.python.org/ftp/python/$PKG_VERSION/Python-$PKG_VERSION.tar.xz"
PKG_SHA256=de414a57119abef52784d8993e341d53aed635fc2b05c2607d9f98a2c5b72032
PKG_DEPENDS="libandroid-support, libandroid-posix-semaphore, libbz2, libexpat, libffi, liblzma, ncurses, openssl, readline"

# Python build trên máy host phải cùng phiên bản minor.
_build_python="$(command -v python$_MAJOR || true)"

PKG_CONFIGURE_ARGS=(
  --with-build-python="${_build_python:-python$_MAJOR}"
  --enable-shared   # bắt buộc: patch 0009 cho mô-đun liên kết với $(BLDLIBRARY) = libpython (Termux build kiểu shared)
  --with-system-ffi --with-system-expat --without-ensurepip
  --enable-loadable-sqlite-extensions
  --with-openssl="$DEPROOT"
  # (giá trị cache của Termux cho cross-compile Android)
  ac_cv_file__dev_ptmx=yes ac_cv_file__dev_ptc=no ac_cv_func_wcsftime=no
  ac_cv_func_ftime=no ac_cv_func_faccessat=no
  ac_cv_func_link=no ac_cv_func_linkat=no
  ac_cv_buggy_getaddrinfo=no ac_cv_little_endian_double=yes
  ac_cv_posix_semaphores_enabled=yes ac_cv_func_sem_open=yes ac_cv_func_sem_timedwait=yes
  ac_cv_func_sem_getvalue=yes ac_cv_func_sem_unlink=yes
  ac_cv_func_shm_open=yes ac_cv_func_shm_unlink=yes
  ac_cv_working_tzset=yes ac_cv_header_sys_xattr_h=no
  ac_cv_func_getgrent=yes   # như Termux; hàm rỗng do android-grp-compat.h cung cấp (xem CPPFLAGS bên dưới)
  # API 24: các hàm sau chưa có trong bionic
  ac_cv_func_fexecve=no ac_cv_func_getlogin_r=no ac_cv_func_getloadavg=no
  ac_cv_func_sem_clockwait=no ac_cv_func_preadv2=no ac_cv_func_pwritev2=no
  ac_cv_func_close_range=no ac_cv_func_copy_file_range=no
)

LDFLAGS="${LDFLAGS/-Wl,--as-needed/} -landroid-posix-semaphore"
export LDFLAGS
CPPFLAGS="${CPPFLAGS:-} -include $PKG_DIR/android-grp-compat.h"
export CPPFLAGS

pkg_pre_configure() {
  [ -n "$_build_python" ] || die "python: cần python$_MAJOR trên máy build (--with-build-python)"
  autoreconf -fi
}

pkg_post_install() {
  ( cd bin
    ln -sf "idle$_MAJOR" idle
    ln -sf "python$_MAJOR" python
    ln -sf "python$_MAJOR-config" python-config
    ln -sf "pydoc$_MAJOR" pydoc )
  ( cd share/man/man1 && ln -sf "python$_MAJOR.1" python.1 ) || true
  rm -rf "lib/python$_MAJOR/test" lib/python$_MAJOR/*/test lib/python$_MAJOR/*/tests
  local m
  for m in _bz2 _curses _lzma _multiprocessing _ssl zlib _ctypes pyexpat; do
    ls "lib/python$_MAJOR/lib-dynload/$m".*.so >/dev/null 2>&1 \
      || die "python: thiếu mô-đun $m (xem log configure/make)"
  done
}
