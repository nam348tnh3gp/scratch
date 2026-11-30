# Build pack riêng (không dùng Termux)

Công thức `packages/<tên>/build.sh` + driver `scripts/scratch-build.sh`. Cùng ý tưởng termux-packages
nhưng toàn bộ nằm trong repo: không clone termux-packages, không Docker, không lấy patch/config từ mạng
của Termux. Đầu ra là `.deb` (đóng bằng `scripts/make-deb.sh`) để `make-spm-index.py` lập index.

## Cách dùng
    export ANDROID_NDK_HOME=/path/to/android-ndk-r26d
    scripts/scratch-build.sh --update-sums bash     # lần đầu: ghi sha256 patch upstream -> packages/bash/SHA256SUMS
    scripts/scratch-build.sh -a aarch64 bash        # ra output/ncurses_*.deb, output/bash_*.deb
    scripts/scratch-build.sh -a all bash            # 4 ABI
    tests/selftest.sh                               # kiểm tra pipeline bằng gcc, không cần NDK/mạng

## Công thức (build.sh)
Biến: `PKG_VERSION PKG_REVISION PKG_SRCURL PKG_SHA256 PKG_DEPENDS PKG_BUILD_DEPENDS PKG_DESCRIPTION
PKG_LICENSE PKG_BUILD_IN_SRC PKG_CONFIGURE_ARGS(mảng)`.
Hook (tuỳ chọn, ghi đè bước mặc định): `pkg_fetch_extra pkg_patch pkg_pre_configure pkg_configure
pkg_make pkg_make_install pkg_post_install` (post_install chạy với cwd = `$STAGE$SCRATCH_PREFIX`).
Hàm tiện ích: `fetch_verified URL TÊN [SHA]`, `sed_checked FILE -e ...` (lỗi nếu mẫu không khớp), `die/log/warn`.
`packages/<tên>/*.patch` được áp tự động (`-p1`), `@SCRATCH_PREFIX@` và `@SCRATCH_APP@` được thay.

## Luồng build một gói
fetch (sha256 bắt buộc) → extract → patch → configure (`--host`, prefix cứng, rpath về prefix) → make →
`make install DESTDIR` → massage → `make-deb.sh`. Phụ thuộc được build trước và nạp vào sysroot riêng
(`.cache/deps/<arch>`), gói sau tìm header/lib qua `-I/-L`/pkg-config.

Massage (thay `termux_step_massage`): lỗi nếu có file ngoài prefix hoặc còn chuỗi `com.termux`; strip ELF;
sửa shebang `#!/bin/sh`, `#!/usr/bin/env X` → `$PREFIX/bin/X`; **cảnh báo** mọi đường dẫn cứng `/etc /usr /tmp /var /bin`
còn sót trong ELF (đây là lỗi hay gặp nhất khi không có patch của Termux).

## So với Termux
- Không có termux-exec, termux-elf-cleaner, bộ patch riêng của Termux → mỗi gói phải tự xử lý đường dẫn cứng
  (xem `pkg_patch` của bash). Cảnh báo ở massage giúp phát hiện sót.
- Không tự có repo prebuilt: mọi phụ thuộc build từ source qua chính công thức của repo này.

## Cần biết trước khi tin kết quả
1. **Công thức bash/ncurses chưa build thử với nguồn thật** (môi trường soạn không có mạng/NDK). Pipeline đã qua
   `tests/selftest.sh`; `sha256` của tarball ghi theo trí nhớ, build sẽ dừng nếu sai. Patch bash dùng `--update-sums` (TOFU).
2. `targetSdk = 35`: từ Android 10, app không `exec` được file ghi được trong `/data/data/<app>/files`. busybox chạy được vì nằm ở
   `jniLibs` (`libbusybox.so`). Binary cài bằng spm (bash...) sẽ bị SELinux chặn nếu chạy trực tiếp. Hướng xử lý: targetSdk ≤ 28
   (cách Termux đang làm), hoặc chạy qua `/system/bin/linker64 <binary>`, hoặc proot. Cần quyết định trước khi phát hành gói.
3. `build-release.yml` xoá `app/src/main/assets` rồi ghi lại `spm` bản chỉ hiểu `.tar.gz`; bản `assets/spm` trong repo thì đọc được
   `.deb`. APK phát hành vì vậy không cài được `.deb` từ index. Nên bỏ heredoc, dùng thẳng `assets/spm` đã có.
4. `scripts/make-spm-index.py` gốc có lỗi cú pháp (`...\n"::`), job publish-repo sẽ fail; bản trong gói này đã sửa.
