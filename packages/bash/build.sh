# bash cho prefix com.tgfn.scratch — viết lại theo công thức Termux (5.3.20), không gọi gì của Termux.
# TRẠNG THÁI: pipeline đã selftest; công thức này CHƯA build thử với nguồn thật (không có mạng/NDK lúc soạn).
# Các sed_checked sẽ báo ngay nếu mẫu không khớp config-top.h của 5.3.
PKG_HOMEPAGE=https://www.gnu.org/software/bash/
PKG_DESCRIPTION="GNU Bourne-Again SHell"
PKG_LICENSE="GPL-3.0"
_MAIN=5.3
_PATCHLEVEL=20
PKG_VERSION="$_MAIN.$_PATCHLEVEL"
PKG_REVISION=0
PKG_SRCURL="https://mirrors.kernel.org/gnu/bash/bash-$_MAIN.tar.gz"
PKG_SHA256=0d5cd86965f869a26cf64f4b71be7b96f90a3ba8b3d74e27e8e9d9d5550f31ba
PKG_DEPENDS="ncurses"
PKG_BUILD_IN_SRC=1

# Dùng readline đi kèm bash (chưa có gói readline riêng). Cache-var giống Termux:
#  - dev_fd=whacky: dùng /proc/self/fd, để process substitution <(...) chạy được
#  - getcwd_malloc=yes: tránh getcwd giả của bash, hỏng khi cha của thư mục không truy cập được (/data)
PKG_CONFIGURE_ARGS=(
  --enable-multibyte --without-bash-malloc --enable-progcomp --with-curses
  bash_cv_job_control_missing=present
  bash_cv_sys_siglist=yes
  bash_cv_func_sigsetjmp=present
  bash_cv_unusable_rtsigs=no
  ac_cv_func_mbsnrtowcs=no
  bash_cv_dev_fd=whacky
  bash_cv_getcwd_malloc=yes
)

# Bash định nghĩa lại từ khoá bool, hỏng với GCC 15: dùng clang cho công cụ chạy trên máy build.
CC_FOR_BUILD="$(command -v clang || command -v gcc)"
export CC_FOR_BUILD

# API 24 thiếu getgrent/setgrent/endgrent (bashline.c dùng): chèn stub qua -include (PKG_DIR đã đặt khi nạp công thức).
CPPFLAGS="$CPPFLAGS -include $PKG_DIR/compat-grp.h"
export CPPFLAGS

# Patch upstream bash53-001..020; sha256 lấy từ công thức Termux, nằm trong packages/bash/SHA256SUMS.
pkg_fetch_extra() {
  _PATCH_FILES=()
  local i n
  for ((i = 1; i <= _PATCHLEVEL; i++)); do
    n=$(printf 'bash%s-%03d' "${_MAIN//./}" "$i")
    fetch_verified "https://mirrors.kernel.org/gnu/bash/bash-$_MAIN-patches/$n" "$n"
    _PATCH_FILES+=("$FETCHED")
  done
}

pkg_patch() {
  local p
  for p in "${_PATCH_FILES[@]}"; do patch -p0 --batch -s < "$p" || die "patch upstream lỗi: $p"; done

  # Android không có /etc, /tmp, /usr, /bin: chuyển đường dẫn cứng vào prefix của app.
  sed_checked config-top.h \
    -e "s|^/\* *#define SYS_BASHRC \"/etc/bash.bashrc\" *\*/|#define SYS_BASHRC \"$SCRATCH_PREFIX/etc/bash.bashrc\"|"
  # Thay chuỗi trong macro theo TÊN macro (không phụ thuộc thứ tự thư mục trong chuỗi gốc).
  sed_checked config-top.h \
    -e "/#[[:space:]]*define[[:space:]]\{1,\}DEFAULT_PATH_VALUE/,/#[[:space:]]*endif/ s|\"[^\"]*\"|\"$SCRATCH_PREFIX/bin:/system/bin:.\"|"
  sed_checked config-top.h \
    -e "/#[[:space:]]*define[[:space:]]\{1,\}STANDARD_UTILS_PATH/,/#[[:space:]]*endif/ s|\"[^\"]*\"|\"$SCRATCH_PREFIX/bin:/system/bin\"|"
  # tmpfile.c: nếu 5.3 không còn literal "/tmp" thì chỉ cảnh báo (bước massage vẫn quét /tmp còn sót).
  sed -i -e "s|\"/tmp\"|\"$SCRATCH_PREFIX/tmp\"|g" lib/sh/tmpfile.c
  grep -q "$SCRATCH_PREFIX/tmp" lib/sh/tmpfile.c || warn "bash: không vá được /tmp trong lib/sh/tmpfile.c, cần kiểm tra thủ công"
}

pkg_post_install() {
  rm -f bin/bashbug share/man/man1/bashbug.1
  mkdir -p etc
  cat > etc/bash.bashrc << 'RC'
# bashrc hệ thống của scratch
[ -z "${PS1:-}" ] && return
PS1='scratch:\w\$ '
RC
}
