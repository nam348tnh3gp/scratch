# libffi 3.8.2 theo Termux. Chưa build thử.
PKG_HOMEPAGE=https://sourceware.org/libffi/
PKG_DESCRIPTION="Thư viện gọi hàm theo nhiều quy ước gọi (FFI)"
PKG_LICENSE="MIT"
PKG_VERSION=3.8.2
PKG_REVISION=0
PKG_SRCURL="https://github.com/libffi/libffi/releases/download/v${PKG_VERSION}/libffi-${PKG_VERSION}.tar.gz"
PKG_SHA256=a699fda2b090c4b46cb79cf60c4dacfce480eb05742c0de66acf3af174a47f92
PKG_DEPENDS=""
PKG_CONFIGURE_ARGS=(--disable-multi-os-directory ac_cv_func_memfd_create=no)

# Android không cho mmap vừa ghi vừa chạy từ userspace (Termux ghi thêm dòng này vào fficonfig.h sau configure).
pkg_make() {
  echo "#define FFI_MMAP_EXEC_WRIT 1" >> fficonfig.h
  make -j"$JOBS"
}
pkg_post_install() { rm -rf "lib/libffi-$PKG_VERSION/include"; }
