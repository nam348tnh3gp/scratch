# libbz2 (bzip2 1.0.8): Makefile gốc không dùng configure; tự build bản shared như Termux. Chưa build thử.
PKG_HOMEPAGE=http://www.bzip.org/
PKG_DESCRIPTION="Thư viện nén bzip2 và lệnh bzip2"
PKG_LICENSE="BSD"
PKG_VERSION=1.0.8
PKG_REVISION=0
PKG_SRCURL="https://fossies.org/linux/misc/bzip2-${PKG_VERSION}.tar.xz"
PKG_SHA256=47fd74b2ff83effad0ddf62074e6fad1f6b4a77a96e121ab421c20a216371a1f
PKG_DEPENDS=""
PKG_BUILD_IN_SRC=1

pkg_configure() { :; }
pkg_make() {
  # bzip2-shared cần rpath về prefix: Makefile gốc không đưa LDFLAGS vào dòng liên kết đó.
  sed_checked Makefile-libbz2_so -e 's|\$(CC) \$(CFLAGS) -o bzip2-shared|$(CC) $(CFLAGS) $(LDFLAGS) -o bzip2-shared|'
  make -f Makefile-libbz2_so CC="$CC" CFLAGS="-fPIC -O2 -D_FILE_OFFSET_BITS=64" LDFLAGS="$LDFLAGS"
}
pkg_make_install() {
  local r="$STAGE$SCRATCH_PREFIX"
  mkdir -p "$r/bin" "$r/lib" "$r/include"
  install -m755 bzip2-shared "$r/bin/bzip2"
  ln -sf bzip2 "$r/bin/bzcat"; ln -sf bzip2 "$r/bin/bunzip2"
  install -m644 bzlib.h "$r/include/bzlib.h"
  install -m755 "libbz2.so.$PKG_VERSION" "$r/lib/libbz2.so.$PKG_VERSION"
  ln -sf "libbz2.so.$PKG_VERSION" "$r/lib/libbz2.so.1.0"
  ln -sf "libbz2.so.$PKG_VERSION" "$r/lib/libbz2.so"
}
