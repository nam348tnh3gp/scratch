# bash cho prefix com.tgfn.scratch — viết lại theo công thức Termux (5.3.20), không gọi gì của Termux.
# TRẠNG THÁI: pipeline đã selftest; công thức này CHƯA build thử với nguồn thật (không có mạng/NDK lúc soạn).
# Patch đường dẫn lấy từ Termux (packages/bash/*.patch, áp tự động); xem NOTICE trong docs/build-pack.md.
PKG_HOMEPAGE=https://www.gnu.org/software/bash/
PKG_DESCRIPTION="GNU Bourne-Again SHell"
PKG_LICENSE="GPL-3.0"
_MAIN=5.3
_PATCHLEVEL=20
PKG_VERSION="$_MAIN.$_PATCHLEVEL"
PKG_REVISION=1
PKG_SRCURL="https://mirrors.kernel.org/gnu/bash/bash-$_MAIN.tar.gz"
PKG_SHA256=0d5cd86965f869a26cf64f4b71be7b96f90a3ba8b3d74e27e8e9d9d5550f31ba
PKG_DEPENDS="libandroid-support, readline"
PKG_BUILD_IN_SRC=1

# Dùng readline cài sẵn (packages/readline), cache-var cross-compile theo Termux:
#  - dev_fd=whacky: dùng /proc/self/fd, để process substitution <(...) chạy được
#  - getcwd_malloc=yes: tránh getcwd giả của bash, hỏng khi thư mục cha không truy cập được (/data)
PKG_CONFIGURE_ARGS=(
  --enable-multibyte --without-bash-malloc --with-installed-readline --enable-progcomp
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

# API 24 thiếu getgrent/setgrent/endgrent/getpwent... (Termux vá thẳng sysroot NDK). Ở đây chèn stub bằng -include,
# CHỈ ở bước make (đặt trên dòng lệnh make nên truyền xuống mọi make con) để không làm nhiễu các phép thử của configure.
# Khi sysroot đã được vá theo ndk-patches của Termux (SCRATCH_NDK_PATCHED=1) thì stub này thừa và còn gây định nghĩa trùng.
_compat_cppflags() {
  if [ "${SCRATCH_NDK_PATCHED:-0}" = 1 ]; then printf '%s' "$CPPFLAGS"
  else printf '%s -include %s/compat-grp.h' "$CPPFLAGS" "$PKG_DIR"; fi
}
pkg_make() { make -j"$JOBS" CPPFLAGS="$(_compat_cppflags)"; }
pkg_make_install() { make install DESTDIR="$STAGE" CPPFLAGS="$(_compat_cppflags)"; }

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
  # Patch đường dẫn của Termux (packages/bash/*.patch) đã được áp trước bước này; ở đây chỉ còn patch upstream.
  local p
  for p in "${_PATCH_FILES[@]}"; do patch -p0 --batch -s < "$p" || die "patch upstream lỗi: $p"; done
}

pkg_post_install() {
  rm -f bin/bashbug share/man/man1/bashbug.1
  # make/cmake/git... gọi $PREFIX/bin/sh (đã vá từ /bin/sh). Termux lấy sh từ gói dash; repo này chưa có dash
  # nên bash cung cấp sh (chạy ở chế độ POSIX khi gọi qua tên sh). Nếu sau này thêm gói dash thì bỏ dòng này.
  ln -sf bash bin/sh
  mkdir -p etc
  subst < "$PKG_DIR/etc-profile" > etc/profile
  subst < "$PKG_DIR/etc-bash.bashrc" > etc/bash.bashrc
}
