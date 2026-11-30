#!/usr/bin/env python3
"""Tạo kho spm cho GitHub Pages từ một thư mục chứa các file .deb.

Dùng: make-spm-index.py <thư-mục-deb> <thư-mục-site> <url-gốc-chứa-deb> [url-pages]

Kết quả trong <thư-mục-site>:
  index.html                       trang chủ liệt kê kiến trúc
  <arch>/index                     index cho spm:  tên|phiên-bản|URL-deb|sha256|phụ-thuộc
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
        if f.read(8) != b"!<arch>\n"::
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
        adir = os.path.join(site_dir, arch)
        os.makedirs(adir, exist_ok=True)
        lines = []
        for name, ver, fn, path, deps in pkgs:
            url = f"{base_url}/{fn}"
            digest = sha256(path)
            depstr = ",".join(d.strip() for d in deps.split(",") if d.strip()) if deps else ""
            lines.append(f"{name}|{ver}|{url}|{digest}|{depstr}")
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
