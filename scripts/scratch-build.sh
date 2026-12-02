#!/usr/bin/env bash
# scratch-build: build gói cho prefix /data/data/com.tgfn.scratch/files/usr bằng NDK,
# công thức nằm trong packages/<tên>/build.sh (cùng ý tưởng termux-packages nhưng độc lập).
#
# Dùng: scripts/scratch-build.sh [-a ARCH[,ARCH...]|all] [-o OUT] [-f] [--update-sums]
#                                [--allow-unverified] [--keep] [-j N] GÓI...
#   -a   aarch64 | arm | i686 | x86_64 | all | host (host = gcc, chỉ để test pipeline)
#   -o   thư mục xuất .deb (mặc định: ./output)
#   -f   build lại gói được yêu cầu dù đã có .deb (phụ thuộc vẫn dùng bản có sẵn)
#   --update-sums       ghi sha256 của file tải về vào packages/<gói>/SHA256SUMS
#   --allow-unverified  cho phép file chưa có sha256 (chỉ cảnh báo)
#   --keep              giữ thư mục làm việc để gỡ lỗi
# Biến môi trường: ANDROID_NDK_HOME (bắt buộc trừ khi -a host), SCRATCH_PKGS_DIR, ANDROID_API
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
PKGS_DIR="${SCRATCH_PKGS_DIR:-$ROOT/packages}"
OUT_DIR="$ROOT/output"
CACHE_DIR="${SCRATCH_CACHE_DIR:-$ROOT/.cache}"
DL_DIR="$CACHE_DIR/downloads"
DEPS_DIR="$CACHE_DIR/deps"
WORK_ROOT="$CACHE_DIR/work"
JOBS="$(nproc 2>/dev/null || echo 2)"
FORCE=0; KEEP=0; UPDATE_SUMS=0; ALLOW_UNVERIFIED=0
ARCHES="aarch64"; PACKAGES=()

# shellcheck source=lib/common.sh
. "$SCRIPT_DIR/lib/common.sh"
# shellcheck source=lib/env.sh
. "$SCRIPT_DIR/lib/env.sh"
# shellcheck source=lib/steps.sh
. "$SCRIPT_DIR/lib/steps.sh"

usage() { sed -n '2,15p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit "${1:-1}"; }

while [ $# -gt 0 ]; do
  case "$1" in
    -a) ARCHES="${2:?thiếu giá trị cho -a}"; shift 2 ;;
    -o) OUT_DIR="$(mkdir -p "${2:?thiếu giá trị cho -o}" && cd "$2" && pwd)"; shift 2 ;;
    -j) JOBS="${2:?}"; shift 2 ;;
    -f) FORCE=1; shift ;;
    --update-sums) UPDATE_SUMS=1; shift ;;
    --allow-unverified) ALLOW_UNVERIFIED=1; shift ;;
    --keep) KEEP=1; shift ;;
    -h|--help) usage 0 ;;
    -*) die "tuỳ chọn không hợp lệ: $1" ;;
    *) PACKAGES+=("$1"); shift ;;
  esac
done
[ ${#PACKAGES[@]} -gt 0 ] || usage 1
[ "$ARCHES" != all ] || ARCHES="aarch64,arm,x86_64,i686"
export UPDATE_SUMS ALLOW_UNVERIFIED

# In ra phụ thuộc của một công thức (chạy trong subshell để không làm bẩn môi trường).
recipe_deps() {
  (
    PKG_NAME="$1"
    PKG_DIR="$PKGS_DIR/$1"
    PKG_DEPENDS=""; PKG_BUILD_DEPENDS=""; PKG_CONFIGURE_ARGS=()
    # shellcheck disable=SC1090
    . "$PKG_DIR/build.sh"
    printf '%s,%s' "$PKG_DEPENDS" "$PKG_BUILD_DEPENDS" \
      | tr ',' '\n' | sed -E 's/\([^)]*\)//g; s/[[:space:]]//g' | { grep -v '^$' || true; } | sort -u | tr '\n' ' '
  )
}

run_recipe() {
  PKG_NAME="$1"
  PKG_DIR="$PKGS_DIR/$PKG_NAME"
  WORK="$WORK_ROOT/$ARCH/$PKG_NAME"
  SRC_DIR="$WORK/src"; BUILD_DIR="$WORK/build"; STAGE="$WORK/stage"
  rm -rf "$WORK"; mkdir -p "$WORK"
  PKG_CONFIGURE_ARGS=()
  # shellcheck disable=SC1090
  . "$PKG_DIR/build.sh"
  [ -n "${PKG_VERSION:-}" ] || die "$PKG_NAME: công thức thiếu PKG_VERSION"
  # Như Termux: gói khai báo phụ thuộc libandroid-support thì link tường minh (các hàm API>=26 mà ndk-patches bỏ guard).
  case "${PKG_DEPENDS:-}" in
    *libandroid-support*) LDFLAGS="$LDFLAGS -Wl,--no-as-needed,-landroid-support,--as-needed"; export LDFLAGS ;;
  esac
  log "[$ARCH] $PKG_NAME $PKG_VERSION"
  step_fetch; step_extract; step_patch; step_configure; step_make; step_install
  step_massage; step_pack
  if [ "$KEEP" != 1 ]; then rm -rf "$WORK"; fi
}

BUILT=""; STACK=""

build_pkg() {   # build_pkg TÊN [top]
  local name="$1" top="${2:-}" d deb deps
  case " $BUILT " in *" $name "*) return 0 ;; esac
  [ -f "$PKGS_DIR/$name/build.sh" ] || die "không có công thức packages/$name/build.sh"
  case " $STACK " in *" $name "*) die "vòng phụ thuộc:$STACK $name" ;; esac
  STACK="$STACK $name"
  deps="$(recipe_deps "$name")"   # gán riêng để lỗi khi nạp công thức làm dừng build
  for d in $deps; do build_pkg "$d"; done
  STACK="${STACK% "$name"}"

  deb=$(find "$OUT_DIR" -maxdepth 1 -name "${name}_*_${ARCH}.deb" 2>/dev/null | sort | tail -1)
  if [ -n "$deb" ] && { [ "$top" != top ] || [ "$FORCE" != 1 ]; }; then
    log "[$ARCH] $name đã có $(basename "$deb"), bỏ qua"
  else
    ( run_recipe "$name" )
    deb=$(find "$OUT_DIR" -maxdepth 1 -name "${name}_*_${ARCH}.deb" | sort | tail -1)
  fi
  # Nạp gói vừa có vào "sysroot phụ thuộc" để gói sau tìm thấy header/lib.
  mkdir -p "$DEPS_DIR/$ARCH"
  ar p "$deb" data.tar.gz | tar -xz -C "$DEPS_DIR/$ARCH"
  BUILT="$BUILT $name"
}

IFS=, read -r -a ARCH_LIST <<< "$ARCHES"
for a in "${ARCH_LIST[@]}"; do
  setup_arch "$a"
  BUILT=""; STACK=""
  rm -rf "$DEPS_DIR/$ARCH"; mkdir -p "$DEPROOT"
  for p in "${PACKAGES[@]}"; do build_pkg "$p" top; done
done
log "Xong. Gói nằm ở $OUT_DIR"
