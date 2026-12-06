# zimg 3.0.6 theo Termux (autoreconf). libc++ liên kết tĩnh. WTFPL. Chưa build thử.
# rev 1: dựng lại có libclang_rt.builtins (env.sh) - rev 0 thiếu __eqtf2 nên ffmpeg không nạp được libzimg.so.
PKG_HOMEPAGE=https://github.com/sekrit-twc/zimg
PKG_DESCRIPTION="Thư viện co giãn, đổi không gian màu và dithering"
PKG_LICENSE="WTFPL"
PKG_VERSION=3.0.6
PKG_REVISION=1
PKG_SRCURL="https://github.com/sekrit-twc/zimg/archive/refs/tags/release-${PKG_VERSION}.tar.gz"
PKG_SHA256=be89390f13a5c9b2388ce0f44a5e89364a20c1c57ce46d382b1fcc3967057577
PKG_DEPENDS=""
PKG_CONFIGURE_ARGS=(--disable-static)
LDFLAGS="${LDFLAGS:-} -static-libstdc++"; export LDFLAGS

pkg_pre_configure() { autoreconf -fi || die "zimg: autoreconf thất bại"; }
