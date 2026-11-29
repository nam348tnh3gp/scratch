#!/data/data/com.termux/files/usr/bin/bash
# Build BusyBox cho prefix cứng /data/data/com.tgfn.scratch/files/usr và công cụ spm
# Dùng: bash ~/build-scratch.sh
#   RECONFIG=1  làm lại cấu hình rồi build lại
#   REBUILD=1   buộc chạy lại make
#   CLEAN=1     xoá mã nguồn, làm lại từ đầu
set -eu

APP_PKG="com.tgfn.scratch"
APP_PREFIX="/data/data/${APP_PKG}/files/usr"
ROOTFS="$HOME/scratch-rootfs"
SRC="$HOME/busybox-src"
REPO="$HOME/scratch-repo"
BB_VER=1.36.1

[ "${CLEAN:-0}" = 1 ] && { echo "==> CLEAN: xoá $SRC"; rm -rf "$SRC"; }

echo "==> 1. Công cụ"
missing=""
command -v proot >/dev/null 2>&1 || missing="$missing proot"
command -v clang >/dev/null 2>&1 || missing="$missing clang"
command -v make  >/dev/null 2>&1 || missing="$missing make"
command -v ar    >/dev/null 2>&1 || missing="$missing binutils"
command -v tar   >/dev/null 2>&1 || missing="$missing tar"
command -v wget  >/dev/null 2>&1 || missing="$missing wget"
command -v bzip2 >/dev/null 2>&1 || missing="$missing bzip2"
if [ -n "$missing" ]; then
  echo "Cài:$missing"
  pkg update -y
  pkg install -y $missing
else
  echo "Đã đủ, bỏ qua."
fi

echo "==> 2. Cây thư mục rootfs (prefix cứng: $APP_PREFIX)"
mkdir -p "$ROOTFS"/{bin,sbin,etc/spm,proc,sys,dev,tmp,var,run,mnt,home,root,usr/bin,usr/sbin,usr/lib} "$REPO"
mkdir -p "$ROOTFS$APP_PREFIX"/{bin,sbin,lib,etc/spm,var/lib/spm/installed,var/cache/spm,tmp}
chmod 1777 "$ROOTFS/tmp" "$ROOTFS$APP_PREFIX/tmp"

echo "==> 3. Mã nguồn BusyBox $BB_VER"
if [ -f "$SRC/Makefile" ]; then
  echo "Đã có mã nguồn, bỏ qua."
else
  rm -rf "$SRC" && mkdir -p "$SRC"
  wget -qO- "https://busybox.net/downloads/busybox-$BB_VER.tar.bz2" | tar -xjf - --strip-components=1 -C "$SRC"
fi
cd "$SRC"
if [ ! -s termux-busybox.config ]; then
  wget -q "https://raw.githubusercontent.com/termux/termux-packages/master/packages/busybox/busybox.config" -O termux-busybox.config
  [ -s termux-busybox.config ] || { rm -f termux-busybox.config; echo "LỖI: tải config thất bại"; exit 1; }
fi

echo "==> 4. Vá mã nguồn và cấu hình"
if [ -f .config-done ] && [ "${RECONFIG:-0}" != 1 ]; then
  echo "Đã cấu hình, bỏ qua."
else
  sed -i 's/struct in6_ifreq/struct bb_in6_ifreq/g' networking/interface.c networking/ifconfig.c

  cp termux-busybox.config .config
  set_y()   { sed -i "/^\(# \)\?CONFIG_$1[ =]/d" .config; echo "CONFIG_$1=y" >> .config; }
  set_n()   { sed -i "/^\(# \)\?CONFIG_$1[ =]/d" .config; echo "# CONFIG_$1 is not set" >> .config; }
  set_str() { sed -i "/^\(# \)\?CONFIG_$1[ =]/d" .config; echo "CONFIG_$1=\"$2\"" >> .config; }

  set_str CROSS_COMPILER_PREFIX ""
  set_str SYSROOT ""
  set_str EXTRA_CFLAGS ""
  set_str EXTRA_LDFLAGS ""
  set_str EXTRA_LDLIBS ""
  set_str PREFIX "$APP_PREFIX"
  set_str FEATURE_CROND_DIR "$APP_PREFIX/var/spool/cron"
  set_str SV_DEFAULT_SERVICE_DIR "$APP_PREFIX/var/service"
  set_n STATIC
  set_n SELINUX
  set_n FEATURE_SHARED_BUSYBOX
  set_n BUILD_LIBBUSYBOX
  set_n FEATURE_SYSLOG
  set_n LOGGER
  set_n IFCONFIG
  set_n TC
  set_n MOUNT
  yes "" | make oldconfig >/dev/null 2>&1
  touch .config-done
fi

echo "==> 5. Biên dịch"
if [ -x busybox ] && [ busybox -nt .config ] && [ "${REBUILD:-0}" != 1 ]; then
  echo "busybox đã build và mới hơn cấu hình, bỏ qua."
else
  echo 'int main(void){return 0;}' > "$TMPDIR/t.c"
  clang "$TMPDIR/t.c" -o "$TMPDIR/t" && "$TMPDIR/t" \
    || { echo "LỖI: clang không biên dịch được."; exit 1; }
  echo "(make chỉ biên dịch các file chưa có, log: ~/build.log)"
  make -k -j"$(nproc)" HOSTCC=clang CC=clang LD=ld.lld \
    EXTRA_CFLAGS="-w" EXTRA_LDFLAGS="" > "$HOME/build.log" 2>&1 || true
  if [ ! -x busybox ]; then
    echo "LỖI BUILD. Các dòng lỗi:"
    grep -E "error:|undefined" "$HOME/build.log" | head -n 30
    echo "Chạy lại script sau khi sửa: các file đã build sẽ được giữ nguyên."
    exit 1
  fi
fi
echo "Số applet: $(./busybox --list | wc -l)"

echo "==> 6. Nạp BusyBox vào rootfs và prefix cứng $APP_PREFIX"
for dest_bin in "$ROOTFS/bin" "$ROOTFS$APP_PREFIX/bin"; do
  mkdir -p "$dest_bin"
  if [ ! -f "$dest_bin/busybox" ] || [ busybox -nt "$dest_bin/busybox" ]; then
    cp busybox "$dest_bin/busybox.new"
    chmod +x "$dest_bin/busybox.new"
    mv -f "$dest_bin/busybox.new" "$dest_bin/busybox"
  fi
  ( cd "$dest_bin" && ./busybox --list | while read -r a; do ln -sf busybox "$a"; done )
done
cd "$HOME"

echo "==> 7. File cấu hình"
write_if_missing() { [ -s "$1" ] || cat > "$1"; }
write_if_missing "$ROOTFS/etc/passwd" << 'EOF'
root:x:0:0:root:/root:/bin/sh
nobody:x:65534:65534:nobody:/:/bin/sh
EOF
write_if_missing "$ROOTFS/etc/group" << 'EOF'
root:x:0:
nobody:x:65534:
EOF
write_if_missing "$ROOTFS/etc/resolv.conf" << 'EOF'
nameserver 8.8.8.8
nameserver 1.1.1.1
EOF
write_if_missing "$ROOTFS/etc/hosts" << 'EOF'
127.0.0.1 localhost
::1 localhost
EOF
write_if_missing "$ROOTFS/etc/hostname" << 'EOF'
scratch-linux
EOF
write_if_missing "$ROOTFS/etc/profile" << EOF
export HOME=/root
export PREFIX="$APP_PREFIX"
export PATH="$APP_PREFIX/bin:$APP_PREFIX/sbin:/bin:/sbin:/usr/bin:/usr/sbin"
export LD_LIBRARY_PATH="$APP_PREFIX/lib"
export TERM=xterm-256color
export PS1='scratch:\w\$ '
EOF
write_if_missing "$ROOTFS/etc/spm/repo" << 'EOF'
/repo
EOF
write_if_missing "$ROOTFS$APP_PREFIX/etc/spm/repo" << 'EOF'
/repo
EOF

echo "==> 8. Nạp spm cho prefix cứng $APP_PREFIX"
cat << SPM_END > "$ROOTFS$APP_PREFIX/bin/spm"
#!/bin/sh
set -eu

APP_PREFIX="$APP_PREFIX"
CONF="\$APP_PREFIX/etc/spm/repo"
DB="\$APP_PREFIX/var/lib/spm"
CACHE="\$APP_PREFIX/var/cache/spm"
INDEX="\$DB/index"
mkdir -p "\$DB/installed" "\$CACHE"

die() { echo "spm: \$*" >&2; exit 1; }

fetch() {
  [ -s "\$CONF" ] || die "chưa đặt repo: \$CONF"
  r=\$(cat "\$CONF")
  case "\$r" in
    http://*|https://*) wget -q -O "\$2" "\$r/\$1" || { rm -f "\$2"; return 1; } ;;
    *) cp "\$r/\$1" "\$2" ;;
  esac
}

need_index() { [ -s "\$INDEX" ] || die "chưa có index, chạy: spm update"; }
entry() { grep "^\$1|" "\$INDEX" | head -n 1 || true; }
field() { echo "\$1" | cut -d'|' -f"\$2"; }
inst_ver() { if [ -f "\$DB/installed/\$1" ]; then head -n 1 "\$DB/installed/\$1"; fi; }

install_one() {
  name="\$1"
  e=\$(entry "\$name")
  [ -n "\$e" ] || die "không tìm thấy gói: \$name"
  ver=\$(field "\$e" 2); file=\$(field "\$e" 3); sum=\$(field "\$e" 4); deps=\$(field "\$e" 5)
  cur=\$(inst_ver "\$name")
  if [ "\$cur" = "\$ver" ]; then echo "\$name \$ver đã cài."; return 0; fi

  for d in \$(echo "\$deps" | tr ',' ' '); do
    [ -n "\$d" ] && install_one "\$d"
  done

  echo "Tải \$name \$ver ..."
  fetch "\$file" "\$CACHE/\$file" || die "tải thất bại: \$file"
  echo "\$sum  \$CACHE/\$file" | sha256sum -c - >/dev/null 2>&1 \
    || { rm -f "\$CACHE/\$file"; die "sai checksum: \$file"; }

  tmp="\$DB/new.list"
  tar -tzf "\$CACHE/\$file" | sed 's|^\./||' | grep -v '/\$' | grep -v '^\$' | sort > "\$tmp" || true

  st="\$CACHE/stage.\$\$"
  rm -rf "\$st"; mkdir -p "\$st"
  tar -xzf "\$CACHE/\$file" -C "\$st"
  while read -r f; do
    [ -n "\$f" ] || continue
    mkdir -p "\$APP_PREFIX/\$(dirname "\$f")"
    mv -f "\$st/\$f" "\$APP_PREFIX/\$f"
  done < "\$tmp"
  rm -rf "\$st"

  { echo "\$ver"; cat "\$tmp"; } > "\$DB/installed/\$name.new"
  if [ -f "\$DB/installed/\$name" ]; then
    tail -n +2 "\$DB/installed/\$name" | while read -r f; do
      grep -qxF "\$f" "\$tmp" || rm -f "\$APP_PREFIX/\$f"
    done
  fi
  mv "\$DB/installed/\$name.new" "\$DB/installed/\$name"
  rm -f "\$tmp"
  echo "Đã cài \$name \$ver vào \$APP_PREFIX"
}

remove_one() {
  [ -f "\$DB/installed/\$1" ] || die "\$1 chưa được cài"
  tail -n +2 "\$DB/installed/\$1" | while read -r f; do rm -f "\$APP_PREFIX/\$f"; done
  rm -f "\$DB/installed/\$1"
  echo "Đã gỡ \$1."
}

upgrade_all() {
  n=0
  for f in "\$DB"/installed/*; do
    [ -f "\$f" ] || continue
    name=\$(basename "\$f")
    e=\$(entry "\$name")
    [ -n "\$e" ] || continue
    [ "\$(head -n 1 "\$f")" = "\$(field "\$e" 2)" ] && continue
    install_one "\$name"
    n=\$((n+1))
  done
  echo "Đã nâng cấp \$n gói."
}

usage() {
  echo "Dùng: spm update | upgrade | up | install <gói...> | remove <gói...> | list | search <từ khoá>"
  exit 1
}

cmd=\${1:-help}
if [ \$# -gt 0 ]; then shift; fi
case "\$cmd" in
  update)  fetch index "\$INDEX.tmp" || die "không tải được index"
           mv "\$INDEX.tmp" "\$INDEX"; echo "Đã cập nhật: \$(wc -l < "\$INDEX") gói." ;;
  upgrade) need_index; upgrade_all ;;
  up)      fetch index "\$INDEX.tmp" || die "không tải được index"
           mv "\$INDEX.tmp" "\$INDEX"; upgrade_all ;;
  install) need_index; [ \$# -gt 0 ] || usage; for p in "\$@"; do install_one "\$p"; done ;;
  remove)  [ \$# -gt 0 ] || usage; for p in "\$@"; do remove_one "\$p"; done ;;
  list)    for f in "\$DB"/installed/*; do
             if [ -f "\$f" ]; then echo "\$(basename "\$f") \$(head -n 1 "\$f")"; fi
           done ;;
  search)  need_index; [ \$# -gt 0 ] || usage; grep -i "\$1" "\$INDEX" | cut -d'|' -f1,2 | tr '|' ' ' || true ;;
  *)       usage ;;
esac
SPM_END
chmod +x "$ROOTFS$APP_PREFIX/bin/spm"
cp "$ROOTFS$APP_PREFIX/bin/spm" "$ROOTFS/usr/bin/spm"
chmod +x "$ROOTFS/usr/bin/spm"

cat << 'BUILD_END' > "$HOME/spm-build.sh"
#!/data/data/com.termux/files/usr/bin/bash
set -eu
[ $# -ge 3 ] || { echo "Dùng: $0 tên phiên_bản thư_mục_stage [deps]"; exit 1; }
REPO="${SPM_REPO:-$HOME/scratch-repo}"
APP_PREFIX="/data/data/com.tgfn.scratch/files/usr"
name=$1; ver=$2; stage=$3; deps=${4:-}

if [ -d "$stage$APP_PREFIX" ]; then
  pack_root="$stage$APP_PREFIX"
else
  pack_root="$stage"
fi

if command -v patchelf >/dev/null 2>&1; then
  find "$pack_root" -type f \( -path "*/bin/*" -o -name "*.so*" \) | while read -r elf; do
    if head -c 4 "$elf" 2>/dev/null | grep -q $'\x7fELF'; then
      patchelf --set-rpath "$APP_PREFIX/lib" "$elf" 2>/dev/null || true
    fi
  done
fi

mkdir -p "$REPO"; touch "$REPO/index"
deb_arch="${SPM_DEB_ARCH:-arm64}"
file="${name}_${ver}_${deb_arch}.deb"
deb_tmp=$(mktemp -d "${TMPDIR:-/tmp}/spmdeb.XXXXXX")
trap 'rm -rf "$deb_tmp"' EXIT
mkdir -p "$deb_tmp/DEBIAN"
printf "2.0\n" > "$deb_tmp/debian-binary"
cat <<EOF > "$deb_tmp/DEBIAN/control"
Package: $name
Version: $ver
Architecture: $deb_arch
Maintainer: tgfn scratch
Depends: $deps
Description: $name package for com.tgfn.scratch
EOF
tar -czf "$deb_tmp/control.tar.gz" --owner=0 --group=0 -C "$deb_tmp/DEBIAN" .
tar -czf "$deb_tmp/data.tar.gz" --owner=0 --group=0 -C "$pack_root" .
ar rcs "$REPO/$file" "$deb_tmp/debian-binary" "$deb_tmp/control.tar.gz" "$deb_tmp/data.tar.gz"
sum=$(sha256sum "$REPO/$file" | cut -d' ' -f1)
{ grep -v "^$name|" "$REPO/index" || true; echo "$name|$ver|$file|$sum|$deps"; } | sort > "$REPO/index.tmp"
mv "$REPO/index.tmp" "$REPO/index"
echo "Đã đóng gói $file"
BUILD_END
chmod +x "$HOME/spm-build.sh"

cat << 'PACK_END' > "$HOME/spm-pack-busybox.sh"
#!/data/data/com.termux/files/usr/bin/bash
set -eu
SRC="$HOME/busybox-src"
REPO="${SPM_REPO:-$HOME/scratch-repo}"
[ -x "$SRC/busybox" ] || { echo "Chưa build busybox: bash ~/build-scratch.sh"; exit 1; }
mkdir -p "$REPO"; touch "$REPO/index"

SUM=$(sha256sum "$SRC/busybox" | cut -d' ' -f1)
if [ "$(cat "$REPO/.busybox.sha" 2>/dev/null || true)" = "$SUM" ]; then
  echo "busybox không đổi so với bản đã đóng gói, bỏ qua."; exit 0
fi

BASE=$("$SRC/busybox" | head -n 1 | sed 's/^BusyBox v\([^ ]*\) .*/\1/')
last=$(grep '^busybox|' "$REPO/index" | cut -d'|' -f2 || true)
case "$last" in
  "$BASE"-*) REV=$(( ${last##*-} + 1 )) ;;
  *) REV=1 ;;
esac
VER="$BASE-$REV"

STAGE=$(mktemp -d "$TMPDIR/bbstage.XXXXXX")
trap 'rm -rf "$STAGE"' EXIT
mkdir -p "$STAGE/bin"
cp "$SRC/busybox" "$STAGE/bin/busybox"
chmod 755 "$STAGE/bin/busybox"
( cd "$STAGE/bin" && ./busybox --list | while read -r a; do ln -sf busybox "$a"; done )

"$HOME/spm-build.sh" busybox "$VER" "$STAGE"
echo "$SUM" > "$REPO/.busybox.sha"
echo "Phiên bản gói: $VER"
PACK_END
chmod +x "$HOME/spm-pack-busybox.sh"

"$HOME/spm-pack-busybox.sh" || echo "(bỏ qua đóng gói busybox)"

cat << 'START_END' > "$HOME/start-scratch.sh"
#!/data/data/com.termux/files/usr/bin/bash
unset LD_PRELOAD
BINDS=""
for p in /system /apex \
         /linkerconfig/ld.config.txt \
         /linkerconfig/com.android.art/ld.config.txt; do
  [ -e "$p" ] && BINDS="$BINDS -b $p"
done
ARGS=()
[ "${FAKE_ROOT:-1}" = 1 ] && ARGS+=(-0)
exec proot "${ARGS[@]}" \
  -r "$HOME/scratch-rootfs" \
  $BINDS \
  -b /dev \
  -b /dev/urandom:/dev/random \
  -b /proc \
  -b /sys \
  -b "$HOME/scratch-repo:/repo" \
  -w /root \
  /bin/sh -l "$@"
START_END
chmod +x "$HOME/start-scratch.sh"

echo "XONG. Prefix cứng: $APP_PREFIX"
