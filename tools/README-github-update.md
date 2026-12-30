# 发布到 GitHub 做更新源

一键隐藏自身的更新走模块 `module.prop` 里的 `updateJson`（现在不再读 `self_update.conf`，123 云盘更新源已删除）。

## 一、首次准备（只需一次）

1. 新建 GitHub 仓库，例如 `Foundcodep/hidehub`。
2. 在 `src/module.prop` 末尾加一行，指向最新 Release 里的 `update.json`：

   ```
   updateJson=https://github.com/Foundcodep/hidehub/releases/latest/download/update.json
   ```

3. 把本目录的 `github-release.yml` 复制到仓库的 `.github/workflows/release.yml`，连同 `tools/` 一起提交。

## 二、以后每次发版

1. 改 `src/module.prop` 的 `version` 和 `versionCode`（`versionCode` 必须递增），提交。
2. 打 tag 并推送：

   ```bash
   git tag v1.33
   git push origin v1.33
   ```

3. GitHub Actions 会自动：
   - 用 `tools/build_zip.py` 打出一键隐藏 ZIP
   - 用 `tools/make_github_update.py` 生成 `update.json`（version / versionCode / zipUrl）
   - 创建 Release 并上传 ZIP 和 `update.json`
4. 手机面板顶部「更新」胶囊会检测到新版本，点卡片/胶囊即可直接下载并刷入（走 `ksud module install`，重启生效）。

## 三、手工执行（不跑 Actions 时）

```bash
python3 tools/build_zip.py --src src --out "hidehub-v1.33.zip"
python3 tools/make_github_update.py --repo Foundcodep/hidehub --tag v1.33 \
    --zip "hidehub-v1.33.zip" --out update.json
```

然后把 `hidehub-v1.33.zip` 和 `update.json` 上传到同一个 GitHub Release（tag 与 `--tag` 一致）。

## 四、子模块更新

- 有 `updateJson` 的子模块（Zygisk Next、LKM SUSFS 管理器、fgetpriority-next、DSH Root Bridge、LSPosed）由面板「更新」统一检测，可一键下载刷入。
- 没有 `updateJson` 的子模块（HMA-OSS UID、FuseHide、SUSFS Guard、UFCS）沿用包内版本，需要我把新版打进一键隐藏包，或手动在管理器里刷入。
