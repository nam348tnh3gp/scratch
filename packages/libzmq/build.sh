# libzmq 4.3.5 theo Termux (autogen.sh, libsodium). libc++ tĩnh. LGPL-2.0. Chưa build thử.
PKG_HOMEPAGE=https://zeromq.org/
PKG_DESCRIPTION="Thư viện nhắn tin ZeroMQ"
PKG_LICENSE="LGPL-2.0"
PKG_VERSION=4.3.5
PKG_REVISION=0
PKG_SRCURL="https://github.com/zeromq/libzmq/releases/download/v${PKG_VERSION}/zeromq-${PKG_VERSION}.tar.gz"
PKG_SHA256=6653ef5910f17954861fe72332e68b03ca6e4d9c7160eb3a8de5a5a913bfab43
PKG_DEPENDS="libsodium"
PKG_CONFIGURE_ARGS=(--with-libsodium --disable-libunwind --disable-Werror --disable-static --without-docs)
LDFLAGS="${LDFLAGS:-} -static-libstdc++"; export LDFLAGS

pkg_pre_configure() { ./autogen.sh || die "libzmq: autogen.sh thất bại"; }
