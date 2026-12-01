# pip 26.3 — nguồn, sha256 và 2 patch (android-api-abi, fix-hardcoded-paths) theo Termux.
# pip là Python thuần nên chỉ cần chép src/pip vào site-packages (không cần setuptools/pip trên máy build):
# tránh việc Termux phải chạy sphinx để dựng man page. Chưa build thử.
PKG_HOMEPAGE=https://pip.pypa.io/
PKG_DESCRIPTION="Công cụ cài gói Python (pip)"
PKG_LICENSE="MIT"
_MAJOR=3.14
PKG_VERSION=26.3
PKG_REVISION=0
PKG_SRCURL="https://github.com/pypa/pip/archive/refs/tags/$PKG_VERSION.tar.gz"
PKG_SHA256=fb51108c23d88269d37da5813d97b5b27395c824b751ba1141a5cf408bcdd658
PKG_DEPENDS="python, ca-certificates"
PKG_BUILD_IN_SRC=1

pkg_configure() { :; }
pkg_make() { :; }
pkg_make_install() {
  local r="$STAGE$SCRATCH_PREFIX"
  local site="$r/lib/python$_MAJOR/site-packages"
  mkdir -p "$site" "$r/bin" "$r/share/doc/python-pip" "$r/share/licenses/python-pip"
  cp -r src/pip "$site/pip"
  find "$site/pip" -name '__pycache__' -prune -exec rm -rf {} +

  # dist-info tối thiểu để `pip list` thấy chính pip
  local di="$site/pip-$PKG_VERSION.dist-info"
  mkdir -p "$di"
  printf 'Metadata-Version: 2.1\nName: pip\nVersion: %s\nSummary: The PyPA recommended tool for installing Python packages.\n' "$PKG_VERSION" > "$di/METADATA"
  echo scratch > "$di/INSTALLER"

  # lệnh pip, pip3, pip3.14
  cat > "$r/bin/pip$_MAJOR" <<SCRIPT
#!$SCRATCH_PREFIX/bin/python$_MAJOR
import re
import sys
from pip._internal.cli.main import main
if __name__ == '__main__':
    sys.argv[0] = re.sub(r'(-script\\.pyw|\\.exe)?\$', '', sys.argv[0])
    sys.exit(main())
SCRIPT
  chmod 755 "$r/bin/pip$_MAJOR"
  ln -sf "pip$_MAJOR" "$r/bin/pip3"
  ln -sf "pip$_MAJOR" "$r/bin/pip"

  install -m644 LICENSE.txt "$r/share/licenses/python-pip/LICENSE.txt"
  install -m644 NEWS.rst README.rst "$r/share/doc/python-pip/" 2>/dev/null || true

  # tắt thông báo cập nhật pip (Termux làm việc này bằng postinst `pip config set`)
  mkdir -p "$r/etc"
  printf '[global]\ndisable-pip-version-check = true\n' > "$r/etc/pip.conf"

  # dùng bó CA của hệ thống thay cho certifi đi kèm
  local certifi="$site/pip/_vendor/certifi/cacert.pem"
  if [ -e "$certifi" ]; then
    rm -f "$certifi"
    ln -s "$SCRATCH_PREFIX/etc/tls/cert.pem" "$certifi"
  fi
}
