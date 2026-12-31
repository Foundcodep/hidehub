#!/usr/bin/env python3
"""同步子模块包到仓库 subs/ 目录，并生成直连 OpenList 的 subs/manifest.json。

规则：
  * subs/ 目录是子模块包的唯一存放处（主包不再内置这些 zip）。
  * 有 updateJson 的子模块：查询更新源 latest versionCode，比 subs/ 现有包新时下载替换；
    更新源比现有包旧时保持现有包不动。
  * 没有 updateJson 的子模块：若在 RELEASE_SOURCES 里登记了 GitHub 仓库（如 HMA-OSS UID），
    自动读取该仓库最新 Release 的 zip 并比较 versionCode；没有登记的仍靠手动替换 subs/ 同名文件。
  * 每次运行生成 subs/manifest.json，清单基址和每个 zip 地址均指向 OpenList；
    GitHub Actions 随后把变化的包上传到 NAS，供手机下载。

用法（在仓库根目录）：
  python3 tools/sync_subs.py           # 检测 + 下载 + 写 manifest
  python3 tools/sync_subs.py --check   # 只报告，不改动文件
"""
import argparse, hashlib, json, os, re, shutil, socket, ssl, sys, urllib.parse, urllib.request, zipfile

ctx = ssl.create_default_context()
ctx.check_hostname = False
ctx.verify_mode = ssl.CERT_NONE
socket.setdefaulttimeout(35)  # 避免单个上游连接无限阻塞整个定时同步
UA = "hidehub-sync"
DEFAULT_BASE = "https://v6.52n.cc:8005/sd/hidehub/subs/"
# 没有 updateJson 的子模块：从这些 GitHub 仓库的 Release 里取最新 zip
RELEASE_SOURCES = {
    "hma_oss_zygisk": "Muzhe2110/HMA-OSS-UID",
    "susfs_guard_lkm": "inforcqb/susfs4ksu-lkm",
}
# 这些仓库把新版本发布为 prerelease（如 SUSFS Guard 的 v2.4.0-rX），需要一并纳入
ALLOW_PRERELEASE = {"inforcqb/susfs4ksu-lkm"}
# 手机面板与安装库共用这个固定顺序；NoMount 是元模块，必须排在最后。
SUBS_ORDER = [
    "zygisksu",
    "hma_oss_zygisk",
    "zygisk_fusehide",
    "susfs_allinone",
    "susfs_guard_lkm",
    "fgetpriority-next",
    "UFCS",
    "dsh-ksu-bridge",
    "ADK_MVP",
    "Aurora_clear",
    "cosa_injector",
    "OFreezer_Tombstone_Optimizer",
    "SingBox_For_Magisk",
    "nomount",
]
TOKEN = os.environ.get("GITHUB_TOKEN") or os.environ.get("GH_TOKEN") or ""
MAX_SINGLE_UPLOAD = 45 * 1024 * 1024
PARTS_SUFFIX = ".parts"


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


def github_api(path, timeout=30):
    headers = {"User-Agent": UA, "Accept": "application/vnd.github+json"}
    if TOKEN:
        headers["Authorization"] = "Bearer " + TOKEN
    req = urllib.request.Request("https://api.github.com" + path, headers=headers)
    return json.loads(urllib.request.urlopen(req, timeout=timeout, context=ctx).read().decode())


def latest_release_zip(repo):
    """返回 GitHub 仓库最新 Release 里的 zip 资产：{version, url, name}。"""
    allow_pre = repo in ALLOW_PRERELEASE
    try:
        rels = github_api("/repos/%s/releases?per_page=10" % repo, timeout=25)
        for r in rels:
            if r.get("draft") or (r.get("prerelease") and not allow_pre):
                continue
            for a in r.get("assets", []):
                if a.get("name", "").endswith(".zip"):
                    return {"version": r.get("tag_name") or "?", "url": a["browser_download_url"], "name": a["name"]}
    except Exception:
        pass  # 没有 token 或 API 限额时退回网页解析
    if allow_pre:
        return None
    try:
        req = urllib.request.Request("https://github.com/%s/releases/latest" % repo, headers={"User-Agent": UA})
        resp = urllib.request.urlopen(req, timeout=25, context=ctx)
        final = resp.geturl()
        m = re.search(r"/releases/tag/([^/?#]+)", final)
        tag = m.group(1) if m else ""
        if not tag:
            return None
        req2 = urllib.request.Request("https://github.com/%s/releases/expanded_assets/%s" % (repo, tag), headers={"User-Agent": UA})
        html = urllib.request.urlopen(req2, timeout=25, context=ctx).read().decode("utf-8", "replace")
        for m2 in re.finditer(r'href="([^"]*/releases/download/[^"]+\.zip)"', html):
            url = m2.group(1)
            if url.startswith("/"):
                url = "https://github.com" + url
            return {"version": tag, "url": url, "name": url.rsplit("/", 1)[-1]}
    except Exception as e:  # noqa: BLE001
        print("  读取 %s 的 Release 失败: %s" % (repo, str(e)[:70]))
    return None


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


def split_parts(path, max_part=MAX_SINGLE_UPLOAD):
    """Split a large ZIP into deterministic parts for OpenList's 50 MB upload limit."""
    size = os.path.getsize(path)
    parent = os.path.dirname(path)
    base = os.path.basename(path)
    # Keep parts flat under subs/ so the existing OpenList uploader can use basename targets.
    for old in sorted(f for f in os.listdir(parent) if f.startswith(base + ".part.")):
        os.remove(os.path.join(parent, old))
    if size <= max_part:
        return []
    expected = set()
    with open(path, "rb") as src:
        index = 0
        while True:
            chunk = src.read(max_part)
            if not chunk:
                break
            part_name = "%s.part.%03d" % (base, index)
            part_path = os.path.join(parent, part_name)
            if not os.path.isfile(part_path) or os.path.getsize(part_path) != len(chunk):
                with open(part_path, "wb") as dst:
                    dst.write(chunk)
            expected.add(part_name)
            index += 1
    return sorted(expected)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--subs-dir", default="subs")
    ap.add_argument("--seed-dir", default="src/payload/modules", help="可选：首次缺包时的来源目录")
    ap.add_argument("--base-url", default=DEFAULT_BASE)
    ap.add_argument("--check", action="store_true", help="只报告，不改动文件")
    ap.add_argument("--offline", action="store_true", help="不查询上游，只用 subs/ 现有包重建 manifest")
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
        source = "remote" if uj else ("release" if mid in RELEASE_SOURCES else "manual")
        if a.offline:
            pass
        elif uj:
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
        elif not a.offline and mid in RELEASE_SOURCES:
            repo = RELEASE_SOURCES[mid]
            info = latest_release_zip(repo)
            if info:
                tmp = path + ".rel.part"
                try:
                    data = http_get(info["url"], timeout=300)
                    with open(tmp, "wb") as f:
                        f.write(data)
                    np = read_prop(tmp)
                    if not np or np.get("id") != mid:
                        print("%s: Release %s 包 id 不匹配，跳过" % (mid, info["version"]))
                    else:
                        rc = int(np.get("versionCode") or 0)
                        if rc > cur:
                            print("%s: 发现新版 %s (vc %d → %d) [GitHub Release %s]" % (mid, info["version"], cur, rc, repo))
                            if not a.check:
                                os.replace(tmp, path)
                                prop = np
                                cur = rc
                                print("  → 已下载并更新 %s (vc %d)" % (fn, cur))
                        else:
                            print("%s: 已是最新（vc %d，Release %s）" % (mid, cur, info["version"]))
                        source = "release"
                except Exception as e:  # noqa: BLE001
                    print("%s: Release 下载失败 (%s)，保留现有 vc %d" % (mid, str(e)[:60], cur))
                finally:
                    if os.path.exists(tmp):
                        os.remove(tmp)
            else:
                print("%s: Release 读取失败，保留现有 vc %d" % (mid, cur))
        else:
            print("%s: 无更新源，保留现有 vc %d（手动更新直接替换 %s）" % (mid, cur, fn))

        file = os.path.basename(path)
        size = os.path.getsize(path)
        parts = []
        if not a.check and size > MAX_SINGLE_UPLOAD:
            parts = split_parts(path)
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
        if size > MAX_SINGLE_UPLOAD and not a.check:
            entries[mid]["parts"] = parts
            entries[mid]["sha256"] = hashlib.sha256(open(path, "rb").read()).hexdigest()

    order_rank = {mid: i for i, mid in enumerate(SUBS_ORDER)}
    items = sorted(
        entries.values(),
        key=lambda it: (order_rank.get(it["id"], len(SUBS_ORDER) - 0.5), it["id"]),
    )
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
