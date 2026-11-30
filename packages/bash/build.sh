# bash cho prefix com.tgfn.scratch — công thức viết lại, không lấy từ termux-packages.
# TRẠNG THÁI: bản nháp; pipeline đã selftest nhưng công thức này CHƯA build thử với nguồn thật
# (môi trường soạn không có mạng/NDK). Các sed_checked sẽ báo ngay nếu mẫu không khớp nguồn.
PKG_HOMEPAGE=https://www.gnu.org/software/bash/
PKG_DESCRIPTION="GNU Bourne-Again SHell"
PKG_LICENSE="GPL-3.0-or-later"
_MAIN=5.2
_PATCHLEVEL=37
PKG_VERSION="$_MAIN.$_PATCHLEVEL"
PKG_REVISION=0
PKG_SRCURL=mirror://gnu/bash/bash-$_MAIN.tar.gz
PKG_SHA256=a139c166df7ff4471c5e0733051642ee5556c1cc8a4a78f145583c5c81ab32fb   # đối chiếu lại với .sig của GNU
PKG_DEPENDS="ncurses"

# Dùng readline đi kèm bash (bớt một gói). Cache-var cho cross-compile: giá trị lấy từ kinh nghiệm
# cross-build bash (OpenEmbedded/Termux), cần kiểm chứng khi build thật.
PKG_CONFIGURE_ARGS=(
  --enable-multibyte --without-bash-malloc --with-curses --disable-rpath
  bash_cv_getcwd_malloc=yes bash_cv_job_control_missing=present
  bash_cv_sys_named_pipes=present bash_cv_func_sigsetjmp=present
  bash_cv_unusable_rtsigs=no bash_cv_func_ctype_nonascii=no
  bash_cv_must_reinstall_sighandlers=no bash_cv_wcontinued_broken=no
  bash_cv_dev_fd=whacky bash_cv_dev_stdin=absent
)

# Patch upstream bash52-001..037: sha256 nằm trong packages/bash/SHA256SUMS.
# Lần đầu: scripts/scratch-build.sh --update-sums bash  (rồi tự đối chiếu với chữ ký GNU và commit file).
pkg_fetch_extra() {
  _PATCH_FILES=()
  local i n
  for ((i = 1; i <= _PATCHLEVEL; i++)); do
    n=$(printf 'bash%s-%03d' "${_MAIN//./}" "$i")
    fetch_verified "mirror://gnu/bash/bash-$_MAIN-patches/$n" "$n"
    _PATCH_FILES+=("$FETCHED")
  done
}

pkg_patch() {
  local p
  for p in "${_PATCH_FILES[@]}"; do patch -p0 --batch -s < "$p" || die "patch upstream lỗi: $p"; done

  # Android không có /etc, /tmp, /usr, /bin: chuyển mọi đường dẫn cứng vào prefix của app.
  sed_checked config-top.h \
    -e "s|^/\* *#define SYS_BASHRC \"/etc/bash.bashrc\" *\*/|#define SYS_BASHRC \"$SCRATCH_PREFIX/etc/bash.bashrc\"|"
  sed_checked config-top.h \
    -e "s|\"/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:.\"|\"$SCRATCH_PREFIX/bin:/system/bin:.\"|"
  sed_checked config-top.h \
    -e "s|\"/bin:/usr/bin:/sbin:/usr/sbin:/etc:/usr/etc\"|\"$SCRATCH_PREFIX/bin:/system/bin\"|"
  sed_checked lib/sh/tmpfile.c -e "s|\"/tmp\"|\"$SCRATCH_PREFIX/tmp\"|g"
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
