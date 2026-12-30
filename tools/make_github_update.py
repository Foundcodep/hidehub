#!/usr/bin/env python3
"""生成 GitHub 更新源用的 update.json，并可选写入 module.prop 的 updateJson。

用法：
  python3 tools/make_github_update.py --repo Foundcodep/hidehub --tag v1.34 \
      --zip "hidehub-v1.34.zip" [--path release] [--set-module-prop]

发布流程：
  1. 把模块包上传到 GitHub Release（tag 例如 v1.32，附件名与 --zip 一致）
  2. 运行本脚本生成 update.json，提交到仓库（默认放在仓库根目录）
  3. 让 module.prop 的 updateJson 指向它，例如
     updateJson=https://github.com/Foundcodep/hidehub/releases/latest/download/update.json
     或 https://OWNER.github.io/REPO/update.json
  4. 面板里点顶部「更新」即可检测，点卡片上的可更新会直接下载并刷入

说明：
  - update.json 的地址固定为 https://github.com/Foundcodep/hidehub/releases/latest/download/update.json
    （GitHub 会跳到最新 release 里的同名附件），不用改成 main 分支路径。
  - 每次发新版本：先把 src/module.prop 的 version/versionCode 改好并提交，再打 tag（如 v1.32）推送。
    仓库里的 .github/workflows/release.yml（模板见 tools/github-release.yml）会自动打包并发布。
"""
import argparse, json, re, sys, os, hashlib
from urllib.parse import quote

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--repo", default="Foundcodep/hidehub", help="OWNER/REPO，默认 Foundcodep/hidehub")
    ap.add_argument("--tag", required=True, help="GitHub Release tag，如 v1.32")
    ap.add_argument("--zip", required=True, help="Release 里的附件文件名（建议纯 ASCII，如 hidehub-v1.33.zip；中文名在 GitHub API 上传时可能被截断）")
    ap.add_argument("--zip-url", default="", help="直接指定 update.json 的 zipUrl（例如 OpenList 公开地址）；留空沿用 GitHub Release 地址")
    ap.add_argument("--version", default="", help="显示版本号，默认从 tag 去掉 v")
    ap.add_argument("--version-code", type=int, default=0, help="versionCode，默认从 src/module.prop 读")
    ap.add_argument("--out", default="update.json", help="输出文件")
    ap.add_argument("--module-prop", default="src/module.prop")
    ap.add_argument("--raw-base", default="", help="module.prop 里 updateJson 的前缀，默认 https://github.com/Foundcodep/hidehub/releases/latest/download")
    ap.add_argument("--set-module-prop", action="store_true", help="把 updateJson 写入 module.prop")
    ap.add_argument("--changelog", default="", help="更新说明（可选）")
    a = ap.parse_args()

    version = a.version or a.tag.lstrip("vV")
    if os.path.isfile(a.module_prop) and not a.version:
        m = re.search(r"^version=(.+)$", open(a.module_prop, encoding="utf-8").read(), re.M)
        if m:
            version = m.group(1).strip()
    vc = a.version_code
    if not vc:
        if os.path.isfile(a.module_prop):
            txt = open(a.module_prop, encoding="utf-8").read()
            m = re.search(r"^versionCode=(\d+)", txt, re.M)
            if m: vc = int(m.group(1))
        if not vc:
            parts = [int(x) for x in re.findall(r"\d+", version)][:4]
            vc = 0
            for p in parts: vc = vc * 100 + p

    # GitHub Release 直链（浏览器可下，curl 会跟随 302 到 objects.githubusercontent.com）
    zip_url = a.zip_url or ("https://github.com/%s/releases/download/%s/%s" % (a.repo, a.tag, quote(a.zip)))
    raw_base = a.raw_base.rstrip("/") or ("https://github.com/%s/releases/latest/download" % a.repo)
    upd = {
        "version": version,
        "versionCode": vc,
        "zipUrl": zip_url,
    }
    if a.changelog:
        upd["changelog"] = a.changelog
    with open(a.out, "w", encoding="utf-8") as f:
        json.dump(upd, f, ensure_ascii=False, indent=2)
        f.write("\n")
    print("已生成", a.out, json.dumps(upd, ensure_ascii=False))

    if a.set_module_prop and os.path.isfile(a.module_prop):
        url = raw_base + "/update.json"
        txt = open(a.module_prop, encoding="utf-8").read()
        if re.search(r"^updateJson=", txt, re.M):
            txt = re.sub(r"^updateJson=.*$", "updateJson=" + url, txt, flags=re.M)
        else:
            txt = txt.rstrip("\n") + "\nupdateJson=" + url + "\n"
        open(a.module_prop, "w", encoding="utf-8").write(txt)
        print("已写入 module.prop: updateJson=" + url)

if __name__ == "__main__":
    main()
