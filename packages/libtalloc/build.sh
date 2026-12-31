# libtalloc 2.6.0 — theo công thức Termux. waf cross-compile với cross-answers; libtalloc.a ghép tay từ các .o như Termux.
# Chưa build thử với NDK thật. sha256 lấy từ công thức Termux (samba.org không tải được từ môi trường soạn nên chưa tự kiểm lại).
PKG_HOMEPAGE=https://talloc.samba.org/talloc/doc/html/index.html
PKG_DESCRIPTION="Hệ thống bộ nhớ phân cấp, đếm tham chiếu, có destructor"
PKG_LICENSE="GPL-3.0"
PKG_VERSION=2.6.0
PKG_REVISION=0
PKG_SRCURL="https://www.samba.org/ftp/talloc/talloc-$PKG_VERSION.tar.gz"
PKG_SHA256=26e4cfaaf37ef924b453079fcc08ef5deb612caf6579b11fe29ebedd6f60d93d
PKG_DEPENDS=""
PKG_BUILD_IN_SRC=1

pkg_configure() {   # cwd = BUILD_DIR (= SRC_DIR); cần python3 trên máy build (waf)
  cat > cross-answers.txt << 'EOF2'
Checking uname sysname type: "Linux"
Checking uname machine type: "dontcare"
Checking uname release type: "dontcare"
Checking uname version type: "dontcare"
Checking simple C program: OK
building library support: OK
Checking for large file support: OK
Checking for -D_FILE_OFFSET_BITS=64: OK
Checking for WORDS_BIGENDIAN: OK
Checking for C99 vsnprintf: OK
Checking for HAVE_SECURE_MKSTEMP: OK
rpath library support: OK
-Wl,--version-script support: FAIL
Checking correct behavior of strtoll: OK
Checking correct behavior of strptime: OK
Checking for HAVE_IFACE_GETIFADDRS: OK
Checking for HAVE_IFACE_IFCONF: OK
Checking for HAVE_IFACE_IFREQ: OK
Checking getconf LFS_CFLAGS: OK
Checking for large file support without additional flags: OK
Checking for working strptime: OK
Checking for HAVE_SHARED_MMAP: OK
Checking for HAVE_MREMAP: OK
Checking for HAVE_INCOHERENT_MMAP: OK
Checking getconf large file support flags work: OK
EOF2
  ./configure --prefix="$SCRATCH_PREFIX" --disable-rpath --disable-python \
    --cross-compile --cross-answers=cross-answers.txt
}

pkg_post_install() {   # cwd = $STAGE$SCRATCH_PREFIX
  ( cd "$SRC_DIR/bin/default" && $AR rcu libtalloc.a talloc*.o )
  install -Dm644 "$SRC_DIR/bin/default/libtalloc.a" lib/libtalloc.a
}
