# libsodium 1.0.22 theo Termux (aarch64: bật crypto extension). ISC. Chưa build thử.
PKG_HOMEPAGE=https://libsodium.org/
PKG_DESCRIPTION="Thư viện mật mã, mạng và chữ ký"
PKG_LICENSE="ISC"
PKG_VERSION=1.0.22
PKG_REVISION=0
PKG_SRCURL="https://github.com/jedisct1/libsodium/archive/refs/tags/${PKG_VERSION}-RELEASE.tar.gz"
PKG_SHA256=5838bb0c3da6148c24ebe531d1ed1297de9a87aea77d426bcd99f289e681631c
PKG_DEPENDS=""
PKG_CONFIGURE_ARGS=(--disable-static)
if [ "${ARCH:-}" = aarch64 ]; then export CFLAGS_ARMCRYPTO="-march=armv8-a+crypto+aes"; fi
