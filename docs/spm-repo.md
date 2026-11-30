# spm repo & .deb

## Định dạng gói
`.deb` giống termux-packages: `ar` gồm `debian-binary`, `control.tar.xz`, `data.tar.xz`;
trong data là đường dẫn đầy đủ `./data/data/com.tgfn.scratch/files/usr/...`.
`scripts/make-deb.sh` đóng gói một thư mục (busybox + spm được đóng bằng script này trong CI).

## Index của spm
Mỗi dòng: `tên|phiên-bản|file-hoặc-URL|sha256|phụ-thuộc,cách,nhau,phẩy`.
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
