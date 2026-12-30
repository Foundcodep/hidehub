#!/usr/bin/env python3
"""把 src/ 打包成模块 zip（ZIP_STORED、固定时间戳与权限，可复现）。"""
import argparse, os, stat, zipfile, hashlib

SH_EXEC = {
    "META-INF/com/google/android/update-binary",
    "action.sh", "bin/hub.sh", "boot-completed.sh", "customize.sh",
    "lib.sh", "post-fs-data.sh", "service.sh", "uninstall.sh",
    "payload/autoconfig.sh", "payload/ksu_umount_off.sh",
    "bin/curl", "bin/curl-core",
}

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--src", default="src")
    ap.add_argument("--out", required=True)
    ap.add_argument("--tpl", default="", help="可选：沿用旧包条目顺序与属性")
    ap.add_argument("--date", default="2025-01-01", help="新增条目时间戳 YYYY-MM-DD")
    ap.add_argument("--time", default="00:00:00", help="新增条目时间 HH:MM:SS")
    a = ap.parse_args()

    files = []
    for r, _d, fs in os.walk(a.src):
        for f in fs:
            p = os.path.join(r, f)
            rel = os.path.relpath(p, a.src).replace(os.sep, "/")
            files.append(rel)
    files.sort()
    y, m, d = [int(x) for x in a.date.split("-")]
    hh, mm, ss = [int(x) for x in a.time.split(":")]

    order = []
    if a.tpl and os.path.isfile(a.tpl):
        with zipfile.ZipFile(a.tpl) as zt:
            for info in zt.infolist():
                if info.filename in files:
                    order.append((info.filename, info.date_time, info.external_attr))
    seen = {x[0] for x in order}
    for rel in files:
        if rel in seen: continue
        mode = 0o755 if rel in SH_EXEC else 0o644
        order.append((rel, (y, m, d, hh, mm, ss), (stat.S_IFREG | mode) << 16))

    if os.path.exists(a.out): os.remove(a.out)
    with zipfile.ZipFile(a.out, "w", zipfile.ZIP_STORED, allowZip64=True) as z:
        for rel, dt, attr in order:
            p = os.path.join(a.src, rel)
            ni = zipfile.ZipInfo(rel, date_time=dt)
            ni.external_attr = attr
            ni.create_system = 0
            ni.compress_type = zipfile.ZIP_STORED
            with open(p, "rb") as f:
                z.writestr(ni, f.read())
    with zipfile.ZipFile(a.out) as z:
        assert z.testzip() is None, "zip corrupted"
        n = len(z.infolist())
    h = hashlib.sha256()
    with open(a.out, "rb") as f:
        for b in iter(lambda: f.read(1 << 20), b""): h.update(b)
    print("built %s entries=%d size=%d sha256=%s" % (a.out, n, os.path.getsize(a.out), h.hexdigest()))

if __name__ == "__main__":
    main()
