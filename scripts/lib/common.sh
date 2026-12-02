# shellcheck shell=bash
# Hàm dùng chung cho scratch-build (không phụ thuộc Termux).

log()  { printf '\033[1;34m==>\033[0m %s\n' "$*" >&2; }
warn() { printf '\033[1;33mCẢNH BÁO:\033[0m %s\n' "$*" >&2; }
die()  { printf '\033[1;31mLỖI:\033[0m %s\n' "$*" >&2; exit 1; }

# Thay @SCRATCH_PREFIX@ / @SCRATCH_APP@ trong patch (giống @TERMUX_PREFIX@ của termux-packages).
subst() {
  sed -e "s|@SCRATCH_PREFIX@|$SCRATCH_PREFIX|g" \
      -e "s|@SCRATCH_HOME@|$SCRATCH_HOME|g" \
      -e "s|@SCRATCH_APP@|$SCRATCH_APP_PACKAGE|g"
}

# sed -i nhưng thất bại nếu file không đổi: nguồn đổi phiên bản -> báo ngay thay vì vá hụt trong im lặng.
# Dùng: sed_checked FILE -e 's/a/b/' ...
sed_checked() {
  local f="$1" before after
  shift
  [ -f "$f" ] || die "sed_checked: không có file $f"
  before=$(sha256sum "$f" | cut -d' ' -f1)
  sed -i "$@" "$f"
  after=$(sha256sum "$f" | cut -d' ' -f1)
  [ "$before" != "$after" ] || die "sed_checked: $f không thay đổi (mẫu không khớp nguồn?): $*"
}

# Tải + kiểm tra sha256. Kết quả: đường dẫn file trong biến FETCHED.
# Thứ tự lấy hash: tham số 3 > PKG_DIR/SHA256SUMS > (UPDATE_SUMS=1 ghi lại) > ALLOW_UNVERIFIED=1 > lỗi.
fetch_verified() {
  local url="$1" name="$2" want="${3:-}" file got
  file="$DL_DIR/$name"
  case "$url" in
    mirror://gnu/*) url="https://ftpmirror.gnu.org/gnu/${url#mirror://gnu/}" ;;
  esac
  mkdir -p "$DL_DIR"
  if [ ! -s "$file" ]; then
    log "Tải $url"
    # Retry mạng lỗi/timeout; dùng temp riêng và xóa nếu toàn bộ retry thất bại.
    if ! curl -fL --connect-timeout 20 --max-time 90 \
        --retry 8 --retry-all-errors --retry-delay 2 --retry-max-time 300 \
        -o "$file.part" "$url"; then
      rm -f "$file.part"
      # Mọi tệp GNU (bash, readline, wget...): thử mirror dự phòng nếu kernel.org bị timeout.
      if [[ "$url" == https://mirrors.kernel.org/gnu/* ]]; then
        fallback="${url/https:\/\/mirrors.kernel.org/https:\/\/ftp.gnu.org}"
        log "Mirror chính lỗi, retry qua $fallback"
        if ! curl -fL --connect-timeout 20 --max-time 90 \
            --retry 5 --retry-all-errors --retry-delay 2 --retry-max-time 180 \
            -o "$file.part" "$fallback"; then
          rm -f "$file.part"
          die "tải thất bại cả mirror chính và dự phòng: $url"
        fi
      else
        die "tải thất bại sau retry: $url"
      fi
    fi
    mv "$file.part" "$file"
  fi
  got=$(sha256sum "$file" | cut -d' ' -f1)
  if [ -z "$want" ] && [ -f "${PKG_DIR:-/nonexistent}/SHA256SUMS" ]; then
    want=$(awk -v n="$name" '$2==n {print $1}' "$PKG_DIR/SHA256SUMS")
  fi
  if [ -n "$want" ]; then
    [ "$got" = "$want" ] || { rm -f "$file"; die "sai sha256 của $name: cần $want, nhận $got"; }
  elif [ "${UPDATE_SUMS:-0}" = 1 ]; then
    echo "$got  $name" >> "$PKG_DIR/SHA256SUMS"
    log "đã ghi sha256 $name vào $PKG_DIR/SHA256SUMS (tự đối chiếu với chữ ký upstream rồi commit)"
  elif [ "${ALLOW_UNVERIFIED:-0}" = 1 ]; then
    warn "$name chưa có sha256 (thực tế: $got)"
  else
    die "thiếu sha256 cho $name (thực tế: $got). Điền PKG_SHA256 / SHA256SUMS hoặc chạy với --update-sums"
  fi
  FETCHED="$file"
}

is_elf() { [ "$(LC_ALL=C head -c4 "$1" 2>/dev/null | od -An -c | tr -d ' ')" = '177ELF' ]; }
