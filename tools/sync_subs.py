#!/usr/bin/env python3
"""同步子模块包到仓库 subs/ 目录，并生成 subs/manifest.json。

规则：
  * subs/ 目录是子模块包的唯一存放处（主包不再内置这些 zip）。
  * 有 updateJson 的子模块：查询更新源 latest versionCode，比 subs/ 现有包新时下载替换；
    更新源比现有包旧时保持现有包不动。
  * 没有 updateJson 的子模块：不会自动下载，把新包手动放到 subs/ 同名文件即可，
    下次运行本脚本会按 zip 内 module.prop 的 versionCode 重新生成清单。
  * 每次运行生成 subs/manifest.json，供手机安装脚本和面板检测/下载。

用法（在仓库根目录）：
  python3 tools/sync_subs.py           # 检测 + 下载 + 写 manifest
  python3 tools/sync_subs.py --check   # 只报告，不改动文件
"""
import argparse, json, os, re, shutil, ssl, sys, urllib.parse, urllib.request, zipfile

ctx = ssl.create_default_context()
ctx.check_hostname = False
ctx.verify_mode = ssl.CERT_NONE
UA = "hidehub-sync"
DEFAULT_BASE = "https://raw.githubusercontent.com/Foundcodep/hidehub/main/subs/"


def read_prop(zpath):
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


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--subs-dir", default="subs")
    ap.add_argument("--seed-dir", default="src/payload/modules", help="可选：首次缺包时的来源目录")
    ap.add_argument("--base-url", default=DEFAULT_BASE)
    ap.add_argument("--check", action="store_true", help="只报告，不改动文件")
    a = ap.parse_args()

    subs = a.subs_dir
    if not a.check:
        os.makedirs(subs, exist_ok=True)
    else:
        if not os.path.isdir(subs):
            print("找不到", subs)
            return 1

    # 首次：从 seed 目录补齐 subs 里还没有的包
    if os.path.isdir(a.seed_dir):
        for fn in sorted(os.listdir(a.seed_dir)):
            if not fn.endswith(".zip"):
                continue
            dst = os.path.join(subs, fn)
            if not os.path.isfile(dst):
                if a.check:
                    print("缺少", fn, "（可用 seed 目录补齐）")
                else:
                    shutil.copyfile(os.path.join(a.seed_dir, fn), dst)
                    print("补齐", fn)

    entries = {}
    for fn in sorted(f for f in os.listdir(subs) if f.endswith(".zip")):
        path = os.path.join(subs, fn)
        prop = read_prop(path)
        if not prop:
            print("脚本: 跳过损坏的包", fn)
            continue
        mid = prop["id"]
        cur = int(prop.get("versionCode") or 0)
        uj = prop.get("updateJson")
        source = "manual"
        if uj:
            source = "remote"
            try:
                remote = fetch_json(uj)
                rc = int(remote.get("versionCode") or 0)
                if rc > cur:
                    print("%s: 发现新版 %s (vc %d → %d)" % (mid, remote.get("version", "?"), cur, rc))
                    if not a.check:
                        if fetch_zip(remote["zipUrl"], path):
                            prop = read_prop(path) or prop
                            cur = int(prop.get("versionCode") or 0)
                            print("  → 已下载并更新 %s (vc %d)" % (fn, cur))
                        else:
                            print("  → 下载失败，保留旧包 vc %d" % cur)
                else:
                    print("%s: 已是最新（vc %d）" % (mid, cur))
            except Exception as e:  # noqa: BLE001
                print("%s: 更新源读取失败 (%s)，保留现有 vc %d" % (mid, str(e)[:60], cur))
        else:
            print("%s: 无更新源，保留现有 vc %d（手动更新直接替换 %s）" % (mid, cur, fn))

        file = os.path.basename(path)
        size = os.path.getsize(path)
        entries[mid] = {
            "id": mid,
            "name": prop.get("name") or mid,
            "version": prop.get("version") or str(cur),
            "versionCode": cur,
            "file": file,
            "size": size,
            "url": a.base_url.rstrip("/") + "/" + urllib.parse.quote(file),
            "source": source,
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

    mpath = os.path.join(subs, "manifest.json")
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
