#!/usr/bin/env bash
# Đóng gói một thư mục PREFIX (có bin/, lib/, ...) thành .deb kiểu termux
# Dùng: make-deb.sh NAME VERSION ARCH PREFIX_DIR OUT_DIR [DEPENDS] [DESC]
#   (nén gzip để busybox của app giải được; Termux dùng xz)
#   ARCH theo Termux: aarch64 | arm | i686 | x86_64 | all
set -euo pipefail

NAME="$1"; VERSION="$2"; ARCH="$3"; PREFIX_DIR="$4"; OUT_DIR="$5"
DEPENDS="${6:-}"
DESC="${7:-$NAME}"
APP_PACKAGE="${TGFN_APP_PACKAGE:-com.tgfn.scratch}"
PREFIX="/data/data/$APP_PACKAGE/files/usr"
MAINTAINER="${DEB_MAINTAINER:-tgfn scratch}"
HOMEPAGE="${DEB_HOMEPAGE:-https://github.com/${GITHUB_REPOSITORY:-tgfn/scratch}}"
EPOCH="${SOURCE_DATE_EPOCH:-$(date +%s)}"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/data$PREFIX" "$WORK/DEBIAN" "$OUT_DIR"
cp -a "$PREFIX_DIR/." "$WORK/data$PREFIX/"

# Giống termux_step_massage: bỏ quyền của group/other, xoá thư mục rỗng.
chmod -Rf u+rw,g-rwx,o-rwx "$WORK/data" || true
find "$WORK/data$PREFIX" -type d -empty -delete 2>/dev/null || true
mkdir -p "$WORK/data$PREFIX"

( cd "$WORK/data" && tar --sort=name --mtime="@$EPOCH" \
    --owner=0 --group=0 --numeric-owner -czf "$WORK/data.tar.gz" -H gnu . )

SIZE=$(du -sk "$WORK/data" | cut -f1)
{
  echo "Package: $NAME"
  echo "Architecture: $ARCH"
  echo "Installed-Size: $SIZE"
  echo "Maintainer: $MAINTAINER"
  echo "Version: $VERSION"
  echo "Homepage: $HOMEPAGE"
  [ -n "$DEPENDS" ] && echo "Depends: $DEPENDS"
  echo "Description: $DESC"
} > "$WORK/DEBIAN/control"

( cd "$WORK/DEBIAN" && tar --sort=name --mtime="@$EPOCH" \
    --owner=0 --group=0 --numeric-owner -czf "$WORK/control.tar.gz" -H gnu . )
echo "2.0" > "$WORK/debian-binary"

DEB="$OUT_DIR/${NAME}_${VERSION}_${ARCH}.deb"
rm -f "$DEB"
( cd "$WORK" && ar cr "$DEB" debian-binary control.tar.gz data.tar.gz )
echo "$DEB"
