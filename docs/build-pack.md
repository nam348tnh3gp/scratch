# Build pack riêng (không dùng Termux)

Công thức `packages/<tên>/build.sh` + driver `scripts/scratch-build.sh`. Cùng ý tưởng termux-packages
nhưng toàn bộ nằm trong repo: không clone termux-packages, không Docker, không lấy patch/config từ mạng
của Termux. Đầu ra là `.deb` (đóng bằng `scripts/make-deb.sh`) để `make-spm-index.py` lập index.

## Cách dùng
    export ANDROID_NDK_HOME=/path/to/android-ndk-r26d
    scripts/scratch-build.sh --update-sums <gói>     # chỉ khi gói chưa có SHA256SUMS (bash đã có sẵn)
    scripts/scratch-build.sh -a aarch64 bash        # build ncurses -> readline -> bash, ra output/*.deb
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
  (bash dùng các `packages/bash/*.patch`). Cảnh báo ở massage giúp phát hiện sót.
- Không tự có repo prebuilt: mọi phụ thuộc build từ source qua chính công thức của repo này.

## Nguồn gốc patch (NOTICE)
Các patch đường dẫn trong `packages/bash`, `packages/readline`, `packages/ncurses`, các patch Android trong `packages/git`, file `etc-profile`, `etc-bash.bashrc`, `inputrc`
và danh sách sha256 patch upstream được lấy từ termux-packages (giấy phép áp dụng cho patch của gói tương ứng,
xem LICENSE.md của termux-packages), chỉ đổi `@TERMUX_PREFIX@` thành `@SCRATCH_PREFIX@` và bỏ phần riêng của Termux
(command-not-found, libandroid-support). Termux còn vá thẳng sysroot NDK (`ndk-patches/*/grp.h.patch`, `pwd.h.patch`...);
pack này thay bằng `packages/bash/compat-grp.h` (stub getgrent/getpwent... cho API 24, chèn bằng `-include`).
Các patch sysroot khác của Termux (paths.h, stdio.h, unistd.h...) CHƯA được mang sang: gói nào cần thì sẽ lộ ra khi build.

## Cần biết trước khi tin kết quả
1. **Công thức bash/readline/ncurses chưa qua build thật hoàn chỉnh**: pipeline qua `tests/selftest.sh`; ncurses (bản cũ) đã build được trên CI.
   Patch Termux áp bằng `patch -p1` nên lệch phiên bản sẽ dừng build với tên patch lỗi.
2. `targetSdk = 35`: từ Android 10, app không `exec` được file ghi được trong `/data/data/<app>/files`. busybox chạy được vì nằm ở
   `jniLibs` (`libbusybox.so`). Binary cài bằng spm (bash...) sẽ bị SELinux chặn nếu chạy trực tiếp. Hướng xử lý: targetSdk ≤ 28
   (cách Termux đang làm), hoặc chạy qua `/system/bin/linker64 <binary>`, hoặc proot. Cần quyết định trước khi phát hành gói.
3. `build-release.yml` xoá `app/src/main/assets` rồi ghi lại `spm` bản chỉ hiểu `.tar.gz`; bản `assets/spm` trong repo thì đọc được
   `.deb`. APK phát hành vì vậy không cài được `.deb` từ index. Nên bỏ heredoc, dùng thẳng `assets/spm` đã có.
4. `scripts/make-spm-index.py` gốc có lỗi cú pháp (`...\n"::`), job publish-repo sẽ fail; bản trong gói này đã sửa.

## Gói kèm APK và gói mới (nano, curl, wget)
- `build-release.yml` tải `bash`, `readline`, `ncurses` (.deb) từ release `packages` vào `assets/<abi>/boot/`; app cài chúng lần đầu
  bằng `DebInstaller.kt` (ar + gzip + tar, không cần dpkg) và ghi vào CSDL spm. Có bash thì shell mặc định là bash, không thì mksh.
  Vì vậy phải chạy **Build packages** (bash) trước khi build APK, nếu không APK không kèm bash (CI chỉ cảnh báo).
- Công thức mới (chưa build thử, cần chạy Build packages để biết kết quả): `ca-certificates` (cert.pem), `openssl` (3.6.5, no-comp),
  `curl` (8.23.0, không HTTP/2-3), `wget` (1.25.0, cần `lzip`), `nano` (9.3, không libmagic). Phụ thuộc: curl/wget -> openssl -> ca-certificates;
  nano -> ncurses. zlib dùng bản trong sysroot NDK. `PKG_SKIP_EXTRACT=1` cho nguồn không phải tarball (cacert.pem).

## git
- Công thức `packages/git` (2.56.1, sha256 lấy từ Termux). Phụ thuộc: `curl` (kèm libcurl), `libexpat`, `openssl`, `ca-certificates`; zlib dùng bản trong NDK.
  Patch Android (nsec, fdsan, chmod .git/config, pthread cancel, daemon syslog, tmpdir, sync_file_range) mang từ Termux, `@TERMUX_PREFIX@` -> `@SCRATCH_PREFIX@`.
- Gọn hơn Termux: `NO_PERL NO_PYTHON NO_TCLTK NO_ICONV NO_GETTEXT`, không pcre2, không man page, không git-gui/gitk/git-svn/send-email.
  `git add -p`, `git pull`, `git clone https://...` vẫn chạy (đã có git-remote-https).
- Máy build cần `$SCRATCH_PREFIX/bin/sh` thật (git chạy script sinh mã bằng `$SHELL_PATH` lúc build, giống Termux). Công thức tự tạo symlink tới
  `/bin/sh` (có `sudo -n` dự phòng, CI ubuntu-latest có sẵn). `curl-config` được chạy bằng `sh` vì shebang của nó đã trỏ vào prefix trên điện thoại.
- Rust: Git 2.5x còn tuỳ chọn, công thức không bật. Nếu Makefile 2.56.1 báo thiếu `cargo`, cần thêm target Android cho rustup hoặc ghim `WITH_RUST=`.
- Chưa build thử. Chạy workflow **Build packages** với `packages = git`, rồi trên điện thoại: `spm update && spm install git`.

## Thanh tiến trình
- **Cài gói kèm APK (lần chạy đầu hoặc APK mới)**: `MainActivity` chạy `prepareEnvironment` ở luồng nền và hiện màn hình có `ProgressBar` + dòng
  "Đang cài <gói> <phiên bản> (i/n)" + phần trăm; xong mới dựng terminal. `DebInstaller.install(deb, onProgress)` báo phần trăm theo vị trí trong tar.
  Nếu không có gói nào cần cài thì không hiện màn hình này (vào thẳng terminal như trước). `configChanges` đã khai báo nên xoay màn hình không chạy lại.
- **`spm install/upgrade` trong terminal**: khi stderr là terminal, `spm` vẽ thanh `[#####.....] 55% gói: giai đoạn` (kiểm tra -> giải nén -> cài file)
  và để wget/curl tự hiện thanh tải. Khi chạy qua pipe/CI, đầu ra giữ nguyên như cũ. Thanh tải thật phụ thuộc busybox/wget có `FEATURE_WGET_STATUSBAR`.

