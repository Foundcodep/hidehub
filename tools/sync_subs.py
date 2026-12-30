#!/usr/bin/env python3
"""同步子模块包到仓库 subs/ 目录，并生成 subs/manifest.json。

规则：
  * 有 updateJson 的子模块：查询更新源最新 versionCode，比按 subs/ 现有包（和包内自带版本）新时，
    下载新包到 subs/；更新源比包内版本旧时保留包内/现有 bundle 版本。
  * 没有 updateJson 的子模块：把 src/payload/modules/ 里的包复制到 subs/（相当于传到项目目录），
    后续你手动替换 subs/ 里的 zip 时，下次运行脚本按 zip 内 module.prop 的 versionCode 重新生成清单。
  * 每次运行生成 subs/manifest.json，供手机面板检测/下载子模块更新。

用法（在仓库根目录）：
  python3 tools/sync_subs.py           # 同步 + 写 manifest
  python3 tools/sync_subs.py --check   # 只报告，不改动文件
"""
import argparse, json, os, re, shutil, ssl, sys, urllib.parse, urllib.request, zipfile

ctx = ssl.create_default_context()
ctx.check_hostname = False
ctx.verify_mode = ssl.CERT_NONE
UA = "hidehub-sync"
DEFAULT_BASE = "https://raw.githubusercontent.com/Foundcodep/hidehub/main/subs/"


def read_prop(zpath):
    """读取 zip 里的 module.prop，返回 dict；损坏/缺失返回 None。"""
    try:
        with zipfile.ZipFile(zpath) as z:
            if z.testzip() is not None:
                return None
            raw = z.read("module.prop").decode("utf-8", "replace")
    except Exception:
        return None
    d = {}
    for line in raw.splitlines():
        if "=" in line:
            k, v = line.split("=", 1)
            d[k.strip()] = v.strip()
    return d if d.get("id") else None


def candidates(url):
    out = [url]
    if "github.com" in url or "githubusercontent.com" in url:
        for pre in ("https://ghproxy.net/", "https://gh-proxy.com/", "https://ghfast.top/"):
            out.append(pre + url)
        m = re.match(r"https://raw\.githubusercontent\.com/([^/]+)/([^/]+)/(.+)", url)
        if m:
            out.append("https://cdn.jsdelivr.net/gh/%s/%s@%s" % m.groups())
    return out


def http_get(url, timeout=30):
    last = None
    for u in candidates(url):
        try:
            req = urllib.request.Request(u, headers={"User-Agent": UA})
            return urllib.request.urlopen(req, timeout=timeout, context=ctx).read()
        except Exception as e:  # noqa: BLE001
            last = e
    raise last or RuntimeError("download failed")


def fetch_json(url):
    return json.loads(http_get(url, timeout=25).decode("utf-8", "replace"))


def fetch_zip(url, dest):
    try:
        data = http_get(url, timeout=300)
    except Exception as e:  # noqa: BLE001
        print("  下载失败:", str(e)[:80])
        return False
    tmp = dest + ".part"
    try:
        with open(tmp, "wb") as f:
            f.write(data)
        with zipfile.ZipFile(tmp) as z:
            if z.testzip() is not None:
                raise ValueError("bad zip")
        os.replace(tmp, dest)
        return True
    except Exception as e:  # noqa: BLE001
        print("  校验失败:", str(e)[:80])
        try:
            os.remove(tmp)
        except OSError:
            pass
        return False


def vc_of(path):
    p = read_prop(path) if os.path.isfile(path) else None
    return int(p.get("versionCode") or 0) if p else -1


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--subs-dir", default="subs")
    ap.add_argument("--src-dir", default="src/payload/modules")
    ap.add_argument("--base-url", default=DEFAULT_BASE)
    ap.add_argument("--check", action="store_true", help="只报告，不改动文件")
    a = ap.parse_args()

    if not os.path.isdir(a.src_dir):
        print("找不到", a.src_dir, "（请在仓库根目录运行）")
        return 1
    if not a.check:
        os.makedirs(a.subs_dir, exist_ok=True)

    entries = {}
    zips = sorted(f for f in os.listdir(a.src_dir) if f.endswith(".zip"))
    for fn in zips:
        bundle = os.path.join(a.src_dir, fn)
        bprop = read_prop(bundle)
        if not bprop:
            print("跳过损坏的包内文件:", fn)
            continue
        mid = bprop["id"]
        bvc = int(bprop.get("versionCode") or 0)
        target = os.path.join(a.subs_dir, fn)
        sprop = read_prop(target) if os.path.isfile(target) else None
        svc = int(sprop.get("versionCode") or 0) if sprop else -1
        uj = bprop.get("updateJson")
        remote = None
        if uj:
            try:
                remote = fetch_json(uj)
            except Exception as e:  # noqa: BLE001
                print("%s: 更新源读取失败 (%s)" % (mid, str(e)[:60]))
        rvc = int(remote.get("versionCode") or 0) if remote else 0
        mes = ""
        if remote and rvc > max(bvc, svc):
            mes = "发现新版 %s (vc %d → %d)" % (remote.get("version", "?"), max(bvc, svc), rvc)
            if not a.check:
                zurl = remote.get("zipUrl")
                got = bool(zurl) and fetch_zip(zurl, target)
                if got:
                    rp = read_prop(target)
                    if rp and rp.get("id") == mid:
                        svc = int(rp.get("versionCode") or 0)
                        print("%s: %s → 已下载到 %s (vc %d)" % (mid, mes, target, svc))
                    else:
                        print("%s: 下载包 id 不符，回退包内版本" % mid)
                        os.remove(target)
                        svc = -1
                if not got or svc < 0:
                    print("%s: 新包下载失败，使用包内/现有版本" % mid)
        elif remote and rvc <= max(bvc, svc):
            mes = "已是最新（更新源 vc %d）" % rvc

        # 没有 updateJson，或 subs 缺包/比包内旧 → 保证 subs 里至少有一份
        if svc < 0 or svc < bvc:
            if a.check:
                print("%s: subs 需更新为包内版本 vc %d" % (mid, bvc))
                svc = bvc
            else:
                shutil.copyfile(bundle, target)
                svc = bvc
                if not mes:
                    mes = "包内版本 vc %d" % bvc
        if not a.check and not mes:
            print("%s: 现有 subs vc %d（包内 vc %d）" % (mid, svc, bvc))

        # 确定当前 subs 里最终版本的元数据
        final_prop = read_prop(os.path.join(a.subs_dir, fn)) if os.path.isfile(os.path.join(a.subs_dir, fn)) else None
        if a.check and (final_prop is None):
            final_prop = bprop
            cur_vc = svc if svc >= 0 else bvc
        else:
            cur_vc = int(final_prop.get("versionCode") or 0) if final_prop else bvc
            final_prop = final_prop or bprop
        if uj and cur_vc > bvc:
            source = "remote"
        elif not uj and cur_vc != bvc:
            source = "manual"
        else:
            source = "bundled"
        entries[mid] = {
            "id": mid,
            "name": final_prop.get("name") or mid,
            "version": final_prop.get("version") or str(cur_vc),
            "versionCode": cur_vc,
            "file": fn,
            "size": os.path.getsize(os.path.join(a.subs_dir, fn)) if os.path.isfile(os.path.join(a.subs_dir, fn)) else 0,
            "url": a.base_url.rstrip("/") + "/" + urllib.parse.quote(fn),
            "source": source,
        }

    # 把 subs/ 里手动的、但不在包内的 zip 也纳入清单
    if os.path.isdir(a.subs_dir):
        for fn in sorted(f for f in os.listdir(a.subs_dir) if f.endswith(".zip")):
            p = read_prop(os.path.join(a.subs_dir, fn))
            if not p:
                continue
            mid = p["id"]
            if mid in entries:
                continue
            entries[mid] = {
                "id": mid,
                "name": p.get("name") or mid,
                "version": p.get("version") or "?",
                "versionCode": int(p.get("versionCode") or 0),
                "file": fn,
                "size": os.path.getsize(os.path.join(a.subs_dir, fn)),
                "url": a.base_url.rstrip("/") + "/" + urllib.parse.quote(fn),
                "source": "manual",
            }

    items = [entries[k] for k in sorted(entries)]
    lines = [
        "{",
        '  "version": 1,',
        '  "base": %s,' % json.dumps(a.base_url, ensure_ascii=False),
        '  "items": [',
    ]
    for i, it in enumerate(items):
        sep = "," if i < len(items) - 1 else ""
        lines.append("    " + json.dumps(it, ensure_ascii=False, separators=(",", ":")) + sep)
    lines += ["  ]", "}"]
    text = "\n".join(lines) + "\n"

    mpath = os.path.join(a.subs_dir, "manifest.json")
    if a.check:
        print("清单预览（%d 项）：" % len(items))
        for it in items:
            print("  %-22s vc=%-10s source=%s" % (it["id"], it["versionCode"], it["source"]))
        return 0
    old = open(mpath, encoding="utf-8").read() if os.path.isfile(mpath) else ""
    if old != text:
        with open(mpath, "w", encoding="utf-8") as f:
            f.write(text)
        print("已更新", mpath, "(%d 项)" % len(items))
    else:
        print("manifest 无变化")
    return 0


if __name__ == "__main__":
    sys.exit(main())
