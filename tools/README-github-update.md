# 发布到 GitHub 做更新源

一键隐藏自身的更新走模块 `module.prop` 里的 `updateJson`（现在不再读 `self_update.conf`，123 云盘更新源已删除）。

## 一、首次准备（只需一次）

1. 新建 GitHub 仓库，例如 `Foundcodep/hidehub`。
2. 在 `src/module.prop` 末尾加一行，指向最新 Release 里的 `update.json`：

   ```
   updateJson=https://github.com/Foundcodep/hidehub/releases/latest/download/update.json
   ```

3. 确认 `.github/workflows/release.yml` 与 `.github/workflows/sync-subs.yml` 存在，连同 `tools/` 一起提交。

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

## 四、子模块如何保持最新

子模块包不再打进主包，统一放在仓库 `subs/` 目录，由下面三层保证安装和检测时拿到最新：

1. **GitHub Actions 定时同步**（`.github/workflows/sync-subs.yml`）
   - 每小时第 17 分钟自动运行（`cron: "17 * * * *"`）。
   - 读取每个子模块 `module.prop` 里的 `updateJson`，发现新版就下载到 `subs/`，重新生成
     `subs/manifest.json` 并自动提交回 `main`。
   - 也可以在 Actions 页面手动点「Run workflow」立即跑一次。

2. **手机安装 / 面板「执行」时**
   - `lib.sh` 的 `ain_install_subs` 先拉 `subs/manifest.json`，版本号比本地缓存新就下载。
   - 下载后还会用 zip 内自带的 `updateJson` **直查一次上游**（`ain_refresh_sub_direct`），
     有更新的版本立即下载替换——即使定时任务还没跑到，安装时也是最新版。
   - 默认**直连** GitHub（有代理时最快）；`subs.conf` 里 `mirror=1` 时，直连失败才回退
     ghproxy → gh-proxy → ghfast → jsDelivr 镜像。
   - 下载包会校验 ZIP 完整性和 `module.prop` 里的 `id`，避免坏包。

3. **面板检测更新**
   - 顶部「更新」胶囊调用 `hub.sh updates`：先查每个模块自带的 `updateJson`，
     再用 `subs/manifest.json` 兜底，发现可更新项后点卡片即可下载并刷入（`ksud module install`）。

**没有 `updateJson` 的模块**：
- HMA-OSS UID、SUSFS Guard 已登记到 `tools/sync_subs.py` 的 `RELEASE_SOURCES`，定时任务直接从它们的
  GitHub Release 取最新 zip（SUSFS Guard 的 `v2.4.0-rX` 是 prerelease，已加入 `ALLOW_PRERELEASE` 一并识别）。
  当前同步结果：HMA-OSS UID 7.7、SUSFS Guard v2.4.0-r9。
- 充电加速（UFCS）没有可用的上游更新源：把新版 zip 覆盖到 `subs/UFCS.zip`，提交后
  `.github/workflows/sync-subs.yml` 的 `push` 触发会重新生成 `manifest.json`；
  手机面板检测或安装时就会拿到新版本。
- 其他没有 `updateJson`、也没登记 Release 源的模块同理：覆盖 `subs/` 同名 zip 即可。
- LSPosed 已从自动安装清单移除（`subs/` 也不再放它的包）：需要时手动刷入
  `LSPosed-v2.2.3-7982-release.zip`，面板仍会显示已装的 LSPosed 卡片。HMA 规则模板中同时移除了
  `org.lsposed.manager`，避免 HMA 把管理器自身的 PackageInfo 过滤掉导致管理器闪退。
- NoMount 元模块（`subs/nomount.zip`）自带更新源，会随定时任务自动同步；安装时排在最后，
  装完自动建 `/data/adb/metamodule` 软链并保持模块可见。
