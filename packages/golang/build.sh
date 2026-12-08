# Go 1.27.4 — theo công thức Termux (golang). Cross-build make.bash với GOOS=android; chạy trên máy đích bằng
# linker /system/bin/linker(64). Patch Termux: đường dẫn resolv.conf/cert/tmp theo prefix, bỏ pidfd/futex_time64,
# sửa liệt kê interface (Android 11+), flock bằng fcntl. Máy build cần Go (GOROOT_BOOTSTRAP hoặc `go` trong PATH).
# Phụ thuộc clang (như Termux) để cgo chạy trên máy: make.bash ghi sẵn tên trình biên dịch C mặc định của đích vào go/cgo,
# nên phải là TÊN có mặt cả lúc build (wrapper tạm) lẫn trên máy (${HOST_TRIPLE}-clang do gói clang cài), không phải đường dẫn NDK trên máy CI. Chưa build thử.
PKG_HOMEPAGE=https://go.dev/
PKG_DESCRIPTION="Trình biên dịch ngôn ngữ Go"
PKG_LICENSE="BSD-3-Clause"
PKG_VERSION=1.27.4
PKG_REVISION=1
PKG_SRCURL="https://go.dev/dl/go$PKG_VERSION.src.tar.gz"
PKG_SHA256=73cfb8571aec0c01177687db87163d46aa20e9779672772891aa17654d9a6099
PKG_DEPENDS="ca-certificates, clang"
PKG_BUILD_IN_SRC=1

pkg_patch() {   # cwd = SRC_DIR; các *.patch trong packages/golang đã được áp dụng trước bước này
  local d="$PKG_DIR/patch-script" f
  for f in src/net/conf_android.go src/net/dnsclient_android.go src/syscall/netlink_android.go src/net/interface_android.go; do
    [ ! -e "$f" ] || die "golang: $f đã tồn tại"
  done
  cp -T src/net/conf.go src/net/conf_android.go
  cp -T src/net/dnsclient_unix.go src/net/dnsclient_android.go
  subst < "$d/fix-hardcoded-etc-resolv-conf.diff" | patch --silent -p1 || die "golang: patch resolv.conf lỗi"
  subst < "$d/remove-pidfd.diff"                  | patch --silent -p1 || die "golang: patch pidfd lỗi"
  subst < "$d/remove-futex_time64.diff"           | patch --silent -p1 || die "golang: patch futex_time64 lỗi"
  cp -T src/syscall/netlink_linux.go src/syscall/netlink_android.go
  cp -T src/net/interface_linux.go src/net/interface_android.go
  subst < "$d/fix-android-netlink.diff"           | patch --silent -p1 || die "golang: patch netlink lỗi"
}

pkg_configure() { :; }

pkg_make() {
  local bootstrap="${GOROOT_BOOTSTRAP:-}"
  if [ -z "$bootstrap" ]; then
    command -v go >/dev/null || die "golang: cần Go trên máy build (đặt GOROOT_BOOTSTRAP hoặc cài go)"
    bootstrap="$(go env GOROOT)"
  fi
  [ -x "$bootstrap/bin/go" ] || die "golang: không thấy $bootstrap/bin/go"

  local goarch goarm="" linker=/system/bin/linker
  case "$ARCH" in
    aarch64) goarch=arm64; linker=/system/bin/linker64 ;;
    arm)     goarch=arm; goarm=7 ;;
    i686)    goarch=386 ;;
    x86_64)  goarch=amd64; linker=/system/bin/linker64 ;;
    *) die "golang: kiến trúc không hỗ trợ: $ARCH" ;;
  esac
  _GODIR="${GOOS:-android}_$goarch"

  # Tên compiler đích ghi vào go/cgo (zdefaultcc.go). Trên máy, gói clang cài ${HOST_TRIPLE}-clang(++) chọn đúng --target.
  # Lúc build, các tên đó trỏ tới compiler NDK qua wrapper tạm (PATH chỉ áp dụng cho make.bash).
  local gocc="$BUILD_DIR/go-target-cc"
  mkdir -p "$gocc"
  printf '#!/bin/sh\nexec "%s" "$@"\n' "$CC"  > "$gocc/${HOST_TRIPLE}-clang"
  printf '#!/bin/sh\nexec "%s" "$@"\n' "$CXX" > "$gocc/${HOST_TRIPLE}-clang++"
  chmod 755 "$gocc/${HOST_TRIPLE}-clang" "$gocc/${HOST_TRIPLE}-clang++"

  # env -u: CC/CFLAGS... của toolchain đích không được lọt vào phần build trên máy host.
  ( cd src
    env -u CFLAGS -u CXXFLAGS -u CPPFLAGS -u LDFLAGS -u GOROOT -u GOFLAGS -u GOARM \
        PATH="$gocc:$PATH" \
        GOOS=android GOARCH="$goarch" ${goarm:+GOARM=$goarm} CGO_ENABLED=1 \
        CC=gcc CXX=g++ CC_FOR_TARGET="${HOST_TRIPLE}-clang" CXX_FOR_TARGET="${HOST_TRIPLE}-clang++" \
        GO_LDFLAGS="-extldflags=-pie" GO_LDSO="$linker" \
        GOROOT_BOOTSTRAP="$bootstrap" GOROOT_FINAL="$SCRATCH_PREFIX/lib/go" PKG_CONFIG= \
        ./make.bash ) || die "golang: make.bash thất bại"

  # Chốt chặn: tên compiler mặc định ghi vào go/cgo không được chứa đường dẫn thư mục build/NDK của máy CI
  # (trên máy Android sẽ không tồn tại -> cgo báo không tìm thấy compiler).
  local zcc
  for zcc in src/cmd/cgo/zdefaultcc.go src/cmd/go/internal/cfg/zdefaultcc.go; do
    [ -f "$zcc" ] || continue
    if grep -n -E 'DefaultC(C|XX)' "$zcc" | grep -q -E '/home/|\.cache|ndk|overlay'; then
      die "golang: $zcc chứa đường dẫn của máy build: $(grep -E 'DefaultC(C|XX)|return "' "$zcc" | head -4 | tr '\n' ' ')"
    fi
  done
}

pkg_make_install() {
  local g="$STAGE$SCRATCH_PREFIX/lib/go" bin
  mkdir -p "$g"/{bin,src,lib,"pkg/tool/$_GODIR",pkg/include}
  if [ -d "bin/$_GODIR" ]; then bin="bin/$_GODIR"; else bin=bin; fi
  cp "$bin"/go "$bin"/gofmt "$g/bin/"
  cp go.env VERSION "$g/"
  cp "pkg/tool/$_GODIR"/* "$g/pkg/tool/$_GODIR/"
  cp -Rf src/* "$g/src/"
  cp pkg/include/* "$g/pkg/include/"
  cp -Rf lib/* "$g/lib/"
  find "$g/src" -path '*/testdata*' -prune -exec rm -rf {} + 2>/dev/null || true
  mkdir -p "$STAGE$SCRATCH_PREFIX/bin"
  ln -sf ../lib/go/bin/go "$STAGE$SCRATCH_PREFIX/bin/go"
  ln -sf ../lib/go/bin/gofmt "$STAGE$SCRATCH_PREFIX/bin/gofmt"
  # Go (bản vá Termux) đọc $PREFIX/etc/resolv.conf; Android không có /etc/resolv.conf nên kèm một file mặc định.
  mkdir -p "$STAGE$SCRATCH_PREFIX/etc"
  printf 'nameserver 8.8.8.8\nnameserver 1.1.1.1\n' > "$STAGE$SCRATCH_PREFIX/etc/resolv.conf"
}
