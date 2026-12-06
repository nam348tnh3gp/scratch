#!/usr/bin/env bash
# Kiểm thử spm (không cần Android/mạng): repo thư mục giả, prefix tạm. Chạy: tests/spm-test.sh [shell]
# shell mặc định là sh; thử thêm: tests/spm-test.sh dash | bash | mksh
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
SH_BIN="${1:-sh}"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
P="$T/usr"; D="$P/var/lib/spm"
mkdir -p "$P/var/repo"
sed "s|^APP_PREFIX=.*|APP_PREFIX=\"$P\"|" "$ROOT/scripts/spm" > "$T/spm"
spm() { "$SH_BIN" "$T/spm" "$@"; }
fail() { echo "SPM TEST FAIL: $*" >&2; exit 1; }
# contains <chuỗi> <mẫu>: so khớp bằng case (không dùng grep -q trong pipeline: pipefail + SIGPIPE làm test chập chờn)
contains() { case "$1" in *"$2"*) return 0 ;; *) return 1 ;; esac; }
has() { [ -f "$D/installed/$1" ]; }

# 3 gói: app -> libdep -> libdep2 (app cũng cần libdep2); libdep có nhiều file để thử xoá theo lô.
for n in app libdep libdep2; do mkdir -p "$T/pk/$n/bin"; echo "$n" > "$T/pk/$n/bin/$n"; done
for i in $(seq 1 450); do echo x > "$T/pk/libdep/bin/f$i"; done
for n in app libdep libdep2; do tar -czf "$P/var/repo/$n-1.0-0.tar.gz" -C "$T/pk/$n" .; done
s() { sha256sum "$P/var/repo/$1-1.0-0.tar.gz" | cut -d' ' -f1; }
z() { wc -c < "$P/var/repo/$1-1.0-0.tar.gz" | tr -d ' '; }
# cột 6 = byte của gói, cột 7 = KiB sau khi cài
{ echo "app|1.0-0|app-1.0-0.tar.gz|$(s app)|libdep, libdep2|$(z app)|8"
  echo "libdep|1.0-0|libdep-1.0-0.tar.gz|$(s libdep)|libdep2|$(z libdep)|1800"
  echo "libdep2|1.0-0|libdep2-1.0-0.tar.gz|$(s libdep2)|libdep2x|$(z libdep2)|8"; } > "$P/var/repo/index"
sed -i 's/|libdep2x|/||/' "$P/var/repo/index"
spm update >/dev/null 2>&1

out=$(spm install app 2>&1) || fail "install lỗi: $out"
has app && has libdep && has libdep2 || fail "install không kéo phụ thuộc"
# đầu ra kiểu apt/dpkg
contains "$out" "Reading package lists... Done" || fail "thiếu dòng Reading package lists"
contains "$out" "The following additional packages will be installed:" || fail "thiếu danh sách additional packages"
contains "$out" "  libdep libdep2" || fail "danh sách additional phải xếp A-Z"
contains "$out" "The following NEW packages will be installed:" || fail "thiếu danh sách NEW packages"
contains "$out" "0 upgraded, 3 newly installed, 0 to remove and 0 not upgraded." || fail "sai dòng tóm tắt: $out"
contains "$out" "Need to get " || fail "thiếu dòng Need to get (index có cột size)"
contains "$out" "After this operation, 1,860 kB of additional disk space will be used." || fail "sai dung lượng sau khi cài: $out"
contains "$out" "Get:1 " || fail "thiếu dòng Get:"
contains "$out" "Fetched " || fail "thiếu dòng Fetched"
contains "$out" "Unpacking libdep2 (1.0-0) ..." || fail "thiếu dòng Unpacking"
contains "$out" "Setting up app (1.0-0) ..." || fail "thiếu dòng Setting up"
# cài lại: apt báo "already the newest version"
out=$(spm install app 2>&1)
contains "$out" "app is already the newest version (1.0-0)." || fail "install lại phải báo already the newest: $out"
out=$(spm install nopkg 2>&1) && fail "install gói không có phải lỗi"
contains "$out" "E: Unable to locate package nopkg" || fail "sai thông báo gói không có: $out"
[ -f "$D/manual/app" ] || fail "app phải là manual"
[ -f "$D/auto/libdep" ] && [ -f "$D/auto/libdep2" ] || fail "phụ thuộc phải có dấu auto"
[ ! -f "$D/auto/app" ] || fail "app không được là auto"

# autoremove không đụng gói còn được cần
out=$(spm autoremove) || fail "autoremove lỗi"
contains "$out" "0 to remove" || fail "autoremove gỡ nhầm: $out"

# remove -k app -> libdep, libdep2 thành mồ côi; -n không gỡ, không -n thì gỡ hết (kể cả 450 file)
spm remove -k app >/dev/null
out=$(spm autoremove -n)
contains "$out" "The following packages will be REMOVED:" || fail "thiếu danh sách REMOVED: $out"
contains "$out" "  libdep libdep2" || fail "autoremove -n không liệt kê đúng: $out"
contains "$out" "Remv libdep [1.0-0]" || fail "autoremove -n phải in dòng Remv: $out"
has libdep || fail "autoremove -n không được gỡ"
spm autoremove >/dev/null
! has libdep && ! has libdep2 || fail "autoremove không gỡ mồ côi"
[ -z "$(find "$P/bin" -type f 2>/dev/null)" ] || fail "còn file sót: $(find "$P/bin" -type f | head -3)"

# gõ tên gói tự động -> thành manual, không bị autoremove
spm install app >/dev/null 2>&1; spm remove -k app >/dev/null
spm install libdep >/dev/null 2>&1
[ -f "$D/manual/libdep" ] && [ ! -f "$D/auto/libdep" ] || fail "install libdep phải chuyển sang manual"
out=$(spm autoremove)
contains "$out" "0 to remove" || fail "autoremove gỡ nhầm gói manual hoặc phụ thuộc của nó: $out"

# spm remove gỡ kèm phụ thuộc không còn ai cần, giữ phụ thuộc đang được cần
out=$(spm remove libdep 2>&1)
contains "$out" "The following packages will be REMOVED:" || fail "thiếu danh sách REMOVED: $out"
contains "$out" "  libdep libdep2" || fail "remove không gỡ kèm libdep2: $out"
contains "$out" "Removing libdep (1.0-0) ..." || fail "thiếu dòng Removing: $out"
! has libdep2 || fail "libdep2 phải bị gỡ kèm"
out=$(spm remove libdep 2>&1)
contains "$out" "Package 'libdep' is not installed, so not removed" || fail "gỡ gói chưa cài phải báo như apt: $out"
echo "SPM TEST OK ($SH_BIN)"
