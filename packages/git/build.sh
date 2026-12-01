# git 2.56.1 (HTTPS qua libcurl+OpenSSL). Công thức + patch Android lấy từ Termux, đổi sang prefix scratch.
# Gọn hơn Termux: không perl/python/tcl-tk (git-svn, gitk, git-gui, send-email), không libiconv/pcre2/gettext/man.
# Rust: cross-compile bằng cargo cho target Android (xem phía dưới).
PKG_HOMEPAGE=https://git-scm.com/
PKG_DESCRIPTION="Hệ thống quản lý phiên bản phân tán"
PKG_LICENSE="GPL-2.0"
PKG_VERSION=2.56.1
PKG_REVISION=0
PKG_SRCURL="https://mirrors.kernel.org/pub/software/scm/git/git-${PKG_VERSION}.tar.xz"
PKG_SHA256=f0b0bf89264b9bd2e1c640363e7529643989da76281600473c50745cd34a607f
# libcurl nằm trong gói curl; zlib dùng bản trong sysroot NDK.
PKG_DEPENDS="curl, libexpat, openssl, ca-certificates"
PKG_BUILD_IN_SRC=1

# Git 2.56 dựng libgitcore.a bằng cargo (không tắt được như "tuỳ chọn"): phải cross-compile Rust cho đúng target Android,
# giống Termux (CARGO_BUILD_TARGET + rust-cross-compilation-fixes.patch thêm --target vào CARGO_ARGS).
if [ -n "${RUST_TARGET:-}" ]; then export CARGO_BUILD_TARGET="$RUST_TARGET"; fi

PKG_CONFIGURE_ARGS=(
  ac_cv_fread_reads_directories=yes ac_cv_header_libintl_h=no
  ac_cv_iconv_omits_bom=no ac_cv_snprintf_returns_bogus=no
  --with-curl --with-expat --with-openssl
  --with-shell="$SCRATCH_PREFIX/bin/sh"
)

# Tham số make dùng chung cho build và install.
git_make_args() {
  GIT_MAKE_ARGS=(
    NO_NSEC=1 NO_GETTEXT=1 NO_ICONV=YesPlease NO_PERL=YesPlease NO_PYTHON=YesPlease NO_TCLTK=YesPlease
    NO_INSTALL_HARDLINKS=1 INSTALL_SYMLINKS=1 CSPRNG_METHOD=openssl
    DEFAULT_PAGER=less
    # curl-config trong sysroot là script (shebang đã trỏ vào prefix trên điện thoại) -> chạy bằng sh của máy build.
    CURL_CONFIG="sh $DEPROOT/bin/curl-config"
  )
}

# Termux dựng sẵn $PREFIX/bin/sh trong image build: git chạy các script sinh mã bằng $SHELL_PATH ngay lúc build,
# nên máy build cần một sh thật tại đúng đường dẫn đó (chỉ là symlink tới /bin/sh).
pkg_pre_configure() {
  if [ ! -x "$SCRATCH_PREFIX/bin/sh" ]; then
    log "git: tạo $SCRATCH_PREFIX/bin/sh -> /bin/sh trên máy build"
    { mkdir -p "$SCRATCH_PREFIX/bin" && ln -sf /bin/sh "$SCRATCH_PREFIX/bin/sh"; } 2>/dev/null \
      || { sudo -n mkdir -p "$SCRATCH_PREFIX/bin" && sudo -n ln -sf /bin/sh "$SCRATCH_PREFIX/bin/sh"; } \
      || die "git: cần $SCRATCH_PREFIX/bin/sh trên máy build (chạy: sudo mkdir -p $SCRATCH_PREFIX/bin && sudo ln -s /bin/sh $SCRATCH_PREFIX/bin/sh)"
  fi
  [ -f "$DEPROOT/bin/curl-config" ] \
    || die "git: thiếu $DEPROOT/bin/curl-config (gói curl phải cài curl-config)"
  # Rust: cần cargo + rustup trên máy build (runner GitHub có sẵn), thêm target Android cho rustc.
  if [ -n "${RUST_TARGET:-}" ]; then
    command -v cargo >/dev/null 2>&1 || die "git: cần cargo trên máy build (cài rustup: https://rustup.rs)"
    command -v rustup >/dev/null 2>&1 || die "git: cần rustup để thêm target $RUST_TARGET"
    rustup target add "$RUST_TARGET" || die "git: rustup target add $RUST_TARGET thất bại"
  fi
}

pkg_make() {
  git_make_args
  make -j"$JOBS" "${GIT_MAKE_ARGS[@]}"
}

pkg_make_install() {
  git_make_args
  make -j"$JOBS" "${GIT_MAKE_ARGS[@]}" install DESTDIR="$STAGE"
  make -C contrib/subtree -j"$JOBS" "${GIT_MAKE_ARGS[@]}" install DESTDIR="$STAGE"
}

pkg_post_install() {
  mkdir -p etc/bash_completion.d
  cp "$SRC_DIR/contrib/completion/git-completion.bash" "$SRC_DIR/contrib/completion/git-prompt.sh" etc/bash_completion.d/
  [ -f libexec/git-core/git-remote-https ] || die "git build thiếu hỗ trợ https (git-remote-https)"
}
