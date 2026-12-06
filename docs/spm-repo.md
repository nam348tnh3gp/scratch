# spm repo & .deb

## Định dạng gói
`.deb` giống termux-packages: `ar` gồm `debian-binary`, `control.tar.gz`, `data.tar.gz` (gzip, để busybox của app giải nén được; spm vẫn nhận cả xz);
trong data là đường dẫn đầy đủ `./data/data/com.tgfn.scratch/files/usr/...`.
`scripts/make-deb.sh` đóng gói một thư mục (busybox + spm được đóng bằng script này trong CI).

## Index của spm
Mỗi dòng: `tên|phiên-bản|file-hoặc-URL|sha256|phụ-thuộc,cách,nhau,phẩy`.
Hai cột tuỳ chọn ở cuối (do `scripts/make-spm-index.py` ghi): `byte-của-deb` và `KiB-sau-khi-cài` (mỗi file làm tròn lên khối 4 KiB như `du`).
spm dùng chúng để in `[1,234 kB]` ở dòng `Get:`, `Need to get ... of archives.` và `After this operation, ...` như apt. Index cũ hoặc
index tự tạo bằng `build-scratch.sh` không có hai cột này thì spm bỏ qua các dòng đó, mọi thứ khác vẫn chạy.

## Đầu ra của spm install / upgrade / remove / autoremove

Đầu ra bắt chước apt 2.8 và dpkg 1.22 của Termux (spm chạy không hỏi xác nhận, nên giống `apt -y`):

```
Reading package lists... Done
Building dependency tree... Done
Reading state information... Done
The following additional packages will be installed:
  libvpx libx264 openssl
The following NEW packages will be installed:
  ffmpeg libvpx libx264 openssl
0 upgraded, 4 newly installed, 0 to remove and 0 not upgraded.
Need to get 7,494 kB of archives.
After this operation, 7,799 kB of additional disk space will be used.
Get:1 https://.../packages libx264 aarch64 1-0 [2,027 kB]
Fetched 7,494 kB in 4s (1,873 kB/s)
Selecting previously unselected package libx264.
(Reading database ... 20 files and directories currently installed.)
Preparing to unpack .../libx264_1-0_aarch64.deb ...
Unpacking libx264 (1-0) ...
Setting up libx264 (1-0) ...
```

- Tải song song tối đa `SPM_JOBS` (mặc định 4); trên terminal có dòng trạng thái `42% [Working] x/y`.
- Mọi gói được tải và kiểm tra sha256 trước khi cài: lỗi thì dừng với `E: Failed to fetch ...` hoặc `E: Hash Sum mismatch ...` mà chưa đụng tới prefix.
- `spm autoremove -n` in thêm các dòng `Remv <gói> [<phiên bản>]` như `apt -s`.
Cột 3 có thể là URL tuyệt đối (index trên GitHub Pages trỏ thẳng tới file trong Release).
`$PREFIX/etc/spm/repo`: mỗi dòng một repo (URL hoặc thư mục); spm thử lần lượt rồi lùi về `$PREFIX/var/repo`.

## Luồng publish
1. `build-release.yml` (push main): build busybox → `.deb` cho 4 ABI → upload lên Release `packages`
   → gọi `publish-repo.yml`.
2. `build-termux-packages.yml` (chạy tay): build gói từ termux-packages với prefix `com.tgfn.scratch`
   → upload `.deb` lên Release `packages` → `publish-repo.yml`.
3. `publish-repo.yml`: tải mọi `.deb` trong Release, chạy `scripts/make-spm-index.py`, deploy Pages:
   - `https://<user>.github.io/<repo>/<arch>/index` (index cho spm; arch = aarch64 | arm | x86_64 | i686)
   - `https://<user>.github.io/<repo>/<arch>/<gói>/` chuyển hướng tới file `.deb` trong Release.

## Link của repo này
Sau khi workflow chạy xong trên main:

- aarch64: https://nam348tnh3gp.github.io/scratch/aarch64/index
- arm: https://nam348tnh3gp.github.io/scratch/arm/index
- x86_64: https://nam348tnh3gp.github.io/scratch/x86_64/index
- i686: https://nam348tnh3gp.github.io/scratch/i686/index

Bật một lần: Settings → Pages → Source: **GitHub Actions**.

## Repo mặc định theo ABI
Khi khởi động, app ghi `$PREFIX/etc/spm/repo` (chỉ khi file chưa có hoặc còn giá trị mặc định cũ `$PREFIX/var/repo`;
repo do người dùng tự đặt được giữ nguyên):

| ABI Android | spm repo |
|---|---|
| arm64-v8a | https://nam348tnh3gp.github.io/scratch/aarch64 |
| armeabi-v7a | https://nam348tnh3gp.github.io/scratch/arm |
| x86_64 | https://nam348tnh3gp.github.io/scratch/x86_64 |
| x86 | https://nam348tnh3gp.github.io/scratch/i686 |

`spm update` tải `<repo>/index`. Muốn đổi tay: `echo https://nam348tnh3gp.github.io/scratch/aarch64 > $PREFIX/etc/spm/repo`.

## spm (một bản gốc: `scripts/spm`)
`scripts/spm` là nguồn duy nhất; `build-release.yml` chép nó vào `assets/spm` và vào từng ABI, không còn heredoc.
- `spm update`: thử lần lượt từng repo trong `$PREFIX/etc/spm/repo` (mỗi dòng một repo, `#` là chú thích), cuối cùng là `$PREFIX/var/repo`.
- `spm install`: cột 3 của index là URL tuyệt đối (Pages -> Release) thì tải thẳng, là tên file thì ghép với từng repo.
  Hỗ trợ `.deb` (dpkg-deb, hoặc `ar x`, hoặc đọc header ar bằng shell + `tail/head`) và `.tar.gz`. Phụ thuộc được cài trước.
- Cần `wget` (hoặc `curl`) hỗ trợ HTTPS, và `unxz`/`xz` cho `.deb` nén xz.

## Gỡ gói và các gói kéo theo
`spm remove <gói...>` gỡ gói và cả các gói nó kéo theo (phụ thuộc, đệ quy) nếu không còn gói nào khác cần chúng
và không do người dùng tự cài. Ví dụ `spm remove ffmpeg` gỡ ffmpeg cùng libx264, libvpx... nhưng giữ `openssl` nếu `curl` còn cần.
- Gói gõ tên khi `spm install` được đánh dấu "tự cài" (`var/lib/spm/manual/<gói>`) và không bị gỡ kèm; gói chỉ được kéo vào làm phụ thuộc thì có thể.
- Phụ thuộc lúc cài được ghi ở `var/lib/spm/deps/<gói>`; gói cài từ bản spm cũ (chưa có file này) lấy phụ thuộc từ index hiện tại và coi như chưa đánh dấu "tự cài".
- `spm remove -k <gói>` chỉ gỡ đúng gói đã nêu. Nếu gói khác còn phụ thuộc vào gói bị gỡ, spm in cảnh báo nhưng vẫn gỡ.
- `spm autoremove` (hoặc `spm auto-remove`) gỡ các gói "cài tự động" mà không còn gói nào cần; `-n` chỉ liệt kê, không gỡ.
  Gói chỉ được kéo vào làm phụ thuộc khi `spm install` được đánh dấu `var/lib/spm/auto/<gói>`. Chỉ những gói có dấu này mới bị
  `autoremove` gỡ: gói cài chủ động (`manual/`), gói kèm APK (bash, readline, ncurses...) và gói cài bằng bản spm cũ không bao giờ bị đụng tới.
  Gõ tên một gói đã ở dạng tự động (`spm install <gói>`) sẽ chuyển nó thành cài chủ động.
- Tốc độ gỡ: danh sách phụ thuộc đọc một lần vào `var/cache/spm/edges.<pid>` bằng lệnh builtin, và file được xoá theo lô ~200 file mỗi lần gọi `rm`,
  nên `spm remove` không còn tốn một tiến trình cho mỗi file/cạnh phụ thuộc (gói lớn như ffmpeg có hàng nghìn file).
