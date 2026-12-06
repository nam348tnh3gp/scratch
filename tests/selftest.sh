#!/usr/bin/env bash
# Tự kiểm tra pipeline (không cần NDK/mạng): build 2 gói giả bằng gcc ("-a host").
# Chạy: tests/selftest.sh
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
PFX=/data/data/com.tgfn.scratch/files/usr

mkdir -p "$T/src/libgreet-1.0" "$T/src/hello-1.0" "$T/tarballs"
cat > "$T/src/libgreet-1.0/greet.h" << 'X'
const char *greet(void);
X
cat > "$T/src/libgreet-1.0/greet.c" << 'X'
#include "greet.h"
const char *greet(void) { return "xin chao"; }
X
printf 'all: libgreet.a\nlibgreet.a: greet.o\n\t$(AR) rcs $@ $^\ninstall:\n\tmkdir -p $(DESTDIR)$(PREFIX)/lib $(DESTDIR)$(PREFIX)/include\n\tcp libgreet.a $(DESTDIR)$(PREFIX)/lib/\n\tcp greet.h $(DESTDIR)$(PREFIX)/include/\n' > "$T/src/libgreet-1.0/Makefile"
cat > "$T/src/hello-1.0/hello.c" << 'X'
#include <stdio.h>
#include <greet.h>
#define CONF "/etc/hello.conf"
#define TMPF "/tmp/hello.tmp"
int main(void) { printf("%s %s %s\n", greet(), CONF, TMPF); return 0; }
X
printf '#!/usr/bin/env sh\necho script\n' > "$T/src/hello-1.0/hello-sh"
printf 'all: hello\nhello: hello.o\n\t$(CC) $(LDFLAGS) -o $@ $^ -lgreet\ninstall:\n\tmkdir -p $(DESTDIR)$(PREFIX)/bin\n\tcp hello hello-sh $(DESTDIR)$(PREFIX)/bin/\n\tchmod +x $(DESTDIR)$(PREFIX)/bin/hello-sh\n' > "$T/src/hello-1.0/Makefile"
for p in libgreet hello; do tar -czf "$T/tarballs/$p-1.0.tar.gz" -C "$T/src" "$p-1.0"; done

export TEST_TARBALLS="$T/tarballs" SCRATCH_PKGS_DIR="$HERE/packages" SCRATCH_CACHE_DIR="$T/cache"
bash "$ROOT/scripts/scratch-build.sh" -a host -o "$T/out" hello

fail() { echo "SELFTEST FAIL: $*" >&2; exit 1; }
deb="$T/out/hello_1.0-2_host.deb"
[ -f "$deb" ] && [ -f "$T/out/libgreet_1.0-0_host.deb" ] || fail "thiếu .deb: $(ls "$T/out")"
list=$(ar p "$deb" data.tar.gz | tar -tz)
echo "$list" | grep -q "^\./data/data/com.tgfn.scratch/files/usr/bin/hello$" || fail "thiếu bin/hello trong deb"
ar p "$deb" control.tar.gz | tar -xzO ./control | grep -q '^Depends: libgreet$' || fail "Depends sai"
ex="$T/ex"; mkdir -p "$ex"; ar p "$deb" data.tar.gz | tar -xz -C "$ex"
[ "$(head -n1 "$ex$PFX/bin/hello-sh")" = "#!$PFX/bin/sh" ] || fail "shebang chưa sửa: $(head -n1 "$ex$PFX/bin/hello-sh")"
strings "$ex$PFX/bin/hello" | grep -q "$PFX/etc/hello.conf" || fail "patch @SCRATCH_PREFIX@ không áp dụng"
mkdir -p "$T/idx-in"; cp "$T/out/"*.deb "$T/idx-in/"
python3 "$ROOT/scripts/make-spm-index.py" "$T/idx-in" "$T/site" "https://example.invalid/dl" >/dev/null
grep -q '^hello|1.0-2|https://example.invalid/dl/hello_1.0-2_host.deb|[0-9a-f]\{64\}|libgreet|[0-9]\{1,\}|[0-9]*$' "$T/site/host/index" || fail "index sai: $(cat "$T/site/host/index")"
echo "SELFTEST OK"
