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
{ echo "app|1.0-0|app-1.0-0.tar.gz|$(s app)|libdep, libdep2"
  echo "libdep|1.0-0|libdep-1.0-0.tar.gz|$(s libdep)|libdep2"
  echo "libdep2|1.0-0|libdep2-1.0-0.tar.gz|$(s libdep2)|"; } > "$P/var/repo/index"
spm update >/dev/null 2>&1

spm install app >/dev/null 2>&1
has app && has libdep && has libdep2 || fail "install không kéo phụ thuộc"
[ -f "$D/manual/app" ] || fail "app phải là manual"
[ -f "$D/auto/libdep" ] && [ -f "$D/auto/libdep2" ] || fail "phụ thuộc phải có dấu auto"
[ ! -f "$D/auto/app" ] || fail "app không được là auto"

# autoremove không đụng gói còn được cần
out=$(spm autoremove) || fail "autoremove lỗi"
contains "$out" "Không có gói nào cần gỡ" || fail "autoremove gỡ nhầm: $out"

# remove -k app -> libdep, libdep2 thành mồ côi; -n không gỡ, không -n thì gỡ hết (kể cả 450 file)
spm remove -k app >/dev/null
out=$(spm autoremove -n)
contains "$out" "libdep libdep2" || fail "autoremove -n không liệt kê đúng: $out"
has libdep || fail "autoremove -n không được gỡ"
spm autoremove >/dev/null
! has libdep && ! has libdep2 || fail "autoremove không gỡ mồ côi"
[ -z "$(find "$P/bin" -type f 2>/dev/null)" ] || fail "còn file sót: $(find "$P/bin" -type f | head -3)"

# gõ tên gói tự động -> thành manual, không bị autoremove
spm install app >/dev/null 2>&1; spm remove -k app >/dev/null
spm install libdep >/dev/null 2>&1
[ -f "$D/manual/libdep" ] && [ ! -f "$D/auto/libdep" ] || fail "install libdep phải chuyển sang manual"
out=$(spm autoremove)
contains "$out" "Không có gói nào cần gỡ" || fail "autoremove gỡ nhầm gói manual hoặc phụ thuộc của nó: $out"

# spm remove gỡ kèm phụ thuộc không còn ai cần, giữ phụ thuộc đang được cần
out=$(spm remove libdep 2>&1)
contains "$out" "Gỡ kèm các gói không còn ai cần: libdep2" || fail "remove không gỡ kèm libdep2: $out"
echo "SPM TEST OK ($SH_BIN)"
