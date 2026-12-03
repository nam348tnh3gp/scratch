# util-linux 2.42.4 đầy đủ theo công thức Termux (lscpu, lsblk, lsns, lsfd, cal, column, dmesg, hexdump, fdisk, mkswap,
# mount, setarch, taskset, nsenter, renice, flock, getopt, more, ...). Dùng các patch Termux (đường dẫn, /dev/block,
# fix-cachestat, lsfd, nsenter...). Bỏ so với Termux: setpriv (cần libcap-ng); lsclocks vẫn build nên cần libandroid-glob (cờ --disable-lsclocks không tồn tại); không dùng patch
# Makemodule.am (đã liên kết -landroid-glob bằng LDFLAGS). Dùng configure.ac.patch (build `col`) nên chạy autoreconf -fi
# trên máy build (cần autoconf, automake, libtool, gettext/autopoint, gtk-doc-tools, pkg-config).
# script/scriptlive cần openpty trong -lutil: bionic không có libutil.so, nên tạo stub INPUT(-lc) trong thư mục tạm. Một gói duy nhất
# (Termux tách libsmartcols, libblkid, libmount, libuuid, ... thành gói con). Chưa build thử.
PKG_HOMEPAGE=https://en.wikipedia.org/wiki/Util-linux
PKG_DESCRIPTION="Tiện ích hệ thống util-linux (lscpu, lsblk, cal, column, hexdump...)"
PKG_LICENSE="GPL-3.0-or-later, GPL-2.0-or-later, LGPL-2.1-or-later, BSD-3-Clause, BSD-4-Clause-UC, ISC"
PKG_VERSION=2.42.4
PKG_REVISION=0
PKG_SRCURL="https://www.kernel.org/pub/linux/utils/util-linux/v${PKG_VERSION%.*}/util-linux-$PKG_VERSION.tar.xz"
PKG_SHA256=fbd62a100ab7bb8746ba0661255c3c48185b1e9021507c624da01fbc696330ec
PKG_DEPENDS="libandroid-glob, libandroid-posix-semaphore, ncurses"

PKG_CONFIGURE_ARGS=(
  ac_cv_func_setns=yes ac_cv_func_statx=no ac_cv_func_unshare=yes ac_cv_func_uselocale=no
  ac_cv_type_struct_statx=no ac_cv_type_struct_fanotify_event_info_header=no
  --disable-setpriv
  --disable-agetty --disable-chmem --disable-copyfilerange --disable-eject --disable-fdformat --disable-hwclock-cmos
  --disable-ipcmk --disable-ipcrm --disable-ipcs --disable-kill --disable-last --disable-liblastlog2 --disable-logger
  --disable-lsmem --disable-makeinstall-chown --disable-makeinstall-setuid --disable-mesg --disable-mountpoint
  --disable-nologin --disable-pivot_root --disable-poman --disable-raw --disable-rfkill --disable-switch_root
  --disable-wall --disable-bash-completion --disable-asciidoc
  --without-systemd --without-udev --without-python --without-readline
)

# không có pkg-config trên máy build: chỉ rõ ncurses (widec; tinfo trỏ về libncursesw).
# (đặt ở mức recipe, không trong pkg_pre_configure vì hook đó chạy trong subshell)
PKG_CONFIGURE_ARGS+=("NCURSESW_CFLAGS=-I$DEPROOT/include/ncursesw" "NCURSESW_LIBS=-lncursesw"
                     "TINFO_CFLAGS=-I$DEPROOT/include/ncursesw" "TINFO_LIBS=-lncursesw")
# prlimit() chỉ có trong bionic 64-bit; 32-bit bỏ year2038
case "$ARCH" in
  aarch64|x86_64) PKG_CONFIGURE_ARGS+=(ac_cv_func_prlimit=yes) ;;
  arm|i686)       PKG_CONFIGURE_ARGS+=(--disable-year2038) ;;
esac
LDFLAGS="${LDFLAGS/-Wl,--as-needed/} -landroid-glob -landroid-posix-semaphore"
if [ -n "${WORK:-}" ]; then
  mkdir -p "$WORK/stubs"; echo 'INPUT(-lc)' > "$WORK/stubs/libutil.so"
  LDFLAGS="$LDFLAGS -L$WORK/stubs"
fi
export LDFLAGS

pkg_patch() {   # cwd = SRC_DIR (sau các *.patch)
  # seccomp của app Android giết tiến trình (SIGSYS) khi gặp syscall lạ như cachestat thay vì trả ENOSYS:
  # cho wrapper cachestat() trả ENOSYS để fincore dùng đường dự phòng thay vì chết.
  if grep -q 'return syscall(SYS_cachestat' misc-utils/fincore.c; then
    sed -i 's|^\([[:space:]]*\)return syscall(SYS_cachestat, \(.*\));|#ifdef __ANDROID__\n\1errno = ENOSYS; return -1;\n#else\n\1return syscall(SYS_cachestat, \2);\n#endif|' misc-utils/fincore.c
    grep -q '^#include <errno.h>' misc-utils/fincore.c || sed -i '0,/^#include/s//#include <errno.h>\n#include/' misc-utils/fincore.c
  else
    echo "cảnh báo: không thấy lời gọi syscall(SYS_cachestat) trong fincore.c, bỏ qua bản vá ENOSYS" >&2
  fi
}

pkg_pre_configure() {   # cwd = SRC_DIR
  autoreconf -fi || die "util-linux: autoreconf thất bại (cần autoconf automake libtool gettext autopoint gtk-doc-tools pkg-config)"
}

pkg_post_install() {   # cwd = $STAGE$SCRATCH_PREFIX
  rm -rf include lib/pkgconfig share/man share/doc
}
