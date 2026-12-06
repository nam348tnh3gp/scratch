#!/usr/bin/env python3
"""Tạo kho spm cho GitHub Pages từ một thư mục chứa các file .deb.

Dùng: make-spm-index.py <thư-mục-deb> <thư-mục-site> <url-gốc-chứa-deb> [url-pages]

Kết quả trong <thư-mục-site>:
  index.html                       trang chủ liệt kê kiến trúc
  <arch>/index                     index cho spm:  tên|phiên-bản|URL-deb|sha256|phụ-thuộc|byte-của-deb|KiB-sau-khi-cài
                                   (hai cột cuối cho spm in "Need to get"/"After this operation" như apt; spm cũ bỏ qua chúng)
  <arch>/index.html                danh sách gói của arch
  <arch>/<tên>/index.html          trang chuyển hướng tới file .deb (meta refresh)
  .nojekyll

<url-gốc-chứa-deb> là nơi thật sự chứa .deb (vd. GitHub Release); Pages chỉ giữ index và link chuyển hướng.
"""
import hashlib
import html
import io
import os
import re
import sys
import tarfile

def read_ar(path):
    members = {}
    with open(path, "rb") as f:
        if f.read(8) != b"!<arch>\n":
            raise ValueError("không phải ar: " + path)
        while True:
            hdr = f.read(60)
            if len(hdr) < 60:
                break
            name = hdr[0:16].decode("ascii", "ignore").strip().rstrip("/")
            size = int(hdr[48:58].decode("ascii").strip() or "0")
            data = f.read(size)
            if size % 2:
                f.read(1)
            members[name] = data
    return members

def read_control(path):
    m = read_ar(path)
    for name, data in m.items():
        if name.startswith("control.tar"):
            with tarfile.open(fileobj=io.BytesIO(data)) as tf:
                for ti in tf.getmembers():
                    if os.path.basename(ti.name) == "control" and ti.isfile():
                        text = tf.extractfile(ti).read().decode("utf-8", "replace")
                        return text
    raise ValueError("không tìm thấy control trong " + path)

def installed_kb(path):
    """Dung lượng sau khi cài (KiB): mỗi file thường làm tròn lên khối 4 KiB như du. None nếu không đọc được data.tar
    (ví dụ nén zstd mà thư viện chuẩn không mở được): khi đó cột để trống và spm bỏ dòng dung lượng."""
    try:
        with open(path, "rb") as f:
            if f.read(8) != b"!<arch>\n":
                return None
            while True:
                hdr = f.read(60)
                if len(hdr) < 60:
                    return None
                name = hdr[0:16].decode("ascii", "ignore").strip().rstrip("/")
                size = int(hdr[48:58].decode("ascii").strip() or "0")
                if name.startswith("data.tar"):
                    total = 0
                    with tarfile.open(fileobj=f, mode="r|*") as tf:
                        for ti in tf:
                            if ti.isreg():
                                total += (ti.size + 4095) // 4096 * 4
                    return total
                f.seek(size + (size % 2), 1)
    except Exception:
        return None

def parse_control(text):
    d = {}
    for line in text.splitlines():
        if ":" in line:
            k, v = line.split(":", 1)
            d[k.strip()] = v.strip()
    return d

def sha256(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        while True:
            b = f.read(1 << 20)
            if not b:
                break
            h.update(b)
    return h.hexdigest()

def _order(c):
    # Thứ tự ký tự theo quy tắc phiên bản Debian: '~' nhỏ hơn mọi thứ (kể cả hết chuỗi), chữ cái nhỏ hơn ký hiệu.
    if c == "~":
        return -1
    if c.isdigit():
        return 0
    if c.isalpha():
        return ord(c)
    return ord(c) + 256

def _cmp_part(a, b):
    # So sánh một đoạn (upstream hoặc revision) theo thuật toán dpkg: xen kẽ phần chữ và phần số.
    while a or b:
        i = 0
        while (i < len(a) and not a[i].isdigit()) or (i < len(b) and not b[i].isdigit()):
            ca = _order(a[i]) if i < len(a) and not a[i].isdigit() else 0
            cb = _order(b[i]) if i < len(b) and not b[i].isdigit() else 0
            if ca != cb:
                return -1 if ca < cb else 1
            i += 1
        a, b = a[i:], b[i:]
        i = 0
        while i < len(a) and a[i].isdigit():
            i += 1
        j = 0
        while j < len(b) and b[j].isdigit():
            j += 1
        na, nb = int(a[:i] or 0), int(b[:j] or 0)
        if na != nb:
            return -1 if na < nb else 1
        a, b = a[i:], b[j:]
    return 0

def _split_version(v):
    epoch = 0
    if ":" in v:
        e, v = v.split(":", 1)
        epoch = int(e) if e.isdigit() else 0
    rev = ""
    if "-" in v:
        v, rev = v.rsplit("-", 1)
    return epoch, v, rev

def version_cmp(a, b):
    """So sánh hai chuỗi phiên bản kiểu Debian (epoch:upstream-revision). Trả về -1, 0 hoặc 1."""
    ea, ua, ra = _split_version(a)
    eb, ub, rb = _split_version(b)
    if ea != eb:
        return -1 if ea < eb else 1
    return _cmp_part(ua, ub) or _cmp_part(ra, rb)

def latest_only(pkgs):
    """pkgs: danh sách (name, ver, fn, path, deps). Mỗi tên gói chỉ giữ bản có phiên bản cao nhất."""
    best = {}
    for item in pkgs:
        cur = best.get(item[0])
        if cur is None or version_cmp(item[1], cur[1]) > 0:
            best[item[0]] = item
    return sorted(best.values(), key=lambda x: x[0])

def main():
    if len(sys.argv) < 4:
        print(__doc__)
        sys.exit(2)
    deb_dir = sys.argv[1]
    site_dir = sys.argv[2]
    base_url = sys.argv[3].rstrip("/")
    pages_url = sys.argv[4].rstrip("/") if len(sys.argv) > 4 else ""

    os.makedirs(site_dir, exist_ok=True)
    with open(os.path.join(site_dir, ".nojekyll"), "w") as f:
        f.write("")

    # Group by arch
    by_arch = {}
    for fn in sorted(os.listdir(deb_dir)):
        if not fn.endswith(".deb"):
            continue
        path = os.path.join(deb_dir, fn)
        try:
            ctrl = parse_control(read_control(path))
        except Exception as e:
            print("skip", fn, e)
            continue
        name = ctrl.get("Package", "")
        ver = ctrl.get("Version", "")
        arch = ctrl.get("Architecture", "all")
        deps = ctrl.get("Depends", "")
        if not name:
            continue
        by_arch.setdefault(arch, []).append((name, ver, fn, path, deps))

    # Write per-arch index
    for arch, pkgs in by_arch.items():
        # Release "packages" giữ mọi bản .deb cũ: index chỉ ghi bản mới nhất của từng gói
        # (spm lấy dòng đầu tiên khớp tên, nên nếu để cả -0 và -1 thì spm cài nhầm bản cũ).
        dropped = len(pkgs)
        pkgs = latest_only(pkgs)
        if dropped != len(pkgs):
            print(f"{arch}: bỏ {dropped - len(pkgs)} bản cũ khỏi index")
        adir = os.path.join(site_dir, arch)
        os.makedirs(adir, exist_ok=True)
        lines = []
        for name, ver, fn, path, deps in pkgs:
            url = f"{base_url}/{fn}"
            digest = sha256(path)
            depstr = ",".join(d.strip() for d in deps.split(",") if d.strip()) if deps else ""
            kb = installed_kb(path)
            lines.append(f"{name}|{ver}|{url}|{digest}|{depstr}|{os.path.getsize(path)}|{'' if kb is None else kb}")
            # redirect page
            pdir = os.path.join(adir, name)
            os.makedirs(pdir, exist_ok=True)
            with open(os.path.join(pdir, "index.html"), "w") as f:
                f.write(f"<!DOCTYPE html><meta http-equiv=\"refresh\" content=\"0;url={url}\">\n")
                f.write(f"<a href=\"{url}\">{html.escape(name)}</a>")
        with open(os.path.join(adir, "index"), "w") as f:
            f.write("\n".join(lines) + "\n")
        # simple html list
        with open(os.path.join(adir, "index.html"), "w") as f:
            f.write(f"<h1>{arch}</h1><ul>")
            for name, ver, fn, path, deps in pkgs:
                f.write(f"<li><a href=\"{name}/\">{html.escape(name)} {html.escape(ver)}</a></li>")
            f.write("</ul>")

    # root index
    with open(os.path.join(site_dir, "index.html"), "w") as f:
        f.write("<h1>spm repos</h1><ul>")
        for arch in sorted(by_arch):
            f.write(f"<li><a href=\"{arch}/index.html\">{arch}</a> (<a href=\"{arch}/index\">index</a>)</li>")
        f.write("</ul>")

    print("done", site_dir)

if __name__ == "__main__":
    main()
