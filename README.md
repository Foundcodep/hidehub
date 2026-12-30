# 一键隐藏（hidehub）

KernelSU / SukiSU / KernelSU Next / Magisk 系通用的「一体化隐藏环境」模块：一个面板统一管理 Zygisk Next、HMA-OSS UID、LKM SUSFS 管理器、SUSFS Guard (LKM)、Zygisk-FuseHide、fgetpriority-next、充电加速、DSH Root Bridge 和 NoMount 元模块，并自动写入它们的隐藏配置。LSPosed 不在自动安装清单里，需要时手动刷入（面板里仍会显示它的卡片并可直接打开管理器）。

- 当前版本：**1.47**（versionCode 147）
- 主包体积：约 **2 MB**（只装面板与配置；子模块在面板「子模块」区按需下载安装，LSPosed 需手动刷入）
- 更新源：`https://github.com/Foundcodep/hidehub/releases/latest/download/update.json`
- 最低要求：Android 10 (API 29)+，arm64 设备

---

## 特性

- **一个面板**：WebUI 里用卡片展示每个子模块的状态（启用/停用、App 是否安装、隐藏规则条数、Zygisk 是否运行、是否待重启），可打开模块自己的界面或 App、开关模块、执行 `action.sh`、卸载。
- **全部配置页**：在面板里直接编辑并重新应用全部配置——Zygisk Next、SUSFS 管理器、内核特性、Kill UID 包名、FuseHide 包名、管理器识别、HMA 规则重载、GitHub 下载加速。
- **GitHub 下载加速器（可选 + 测速）**：面板顶部「USB调试」旁边的「加速」胶囊可直接测速；完整选项在「全部配置 → GitHub 下载加速」。可手动选用直连 / ghproxy.net / gh-proxy.com / ghfast.top / jsDelivr 之一，写入 `subs.conf` 的 `mirror_prefix`，之后面板检测更新、下载子模块与更新包都会优先走它，失败再回退直连。默认留空 = 纯直连。
- **安装时自选方式**：刷入时用音量键选择「全新安装（清空 /data/adb 旧残留）」或「覆盖安装（保留现有数据）」，15 秒不按键自动判断。
- **面板里装子模块**：刷入只装面板与配置。打开面板后「子模块」区列出全部子模块状态：未安装 → 安装，版本较旧 → 更新，版本相同 → 跳过；也可点「全部安装 / 更新」。
- **自动检测更新**：顶部「更新」胶囊检查所有子模块与主包，可一键下载并交给管理器安装（`ksud` / `magisk` / `apd`），**安装输出在面板弹窗里实时显示**；安装前先拉版本，版本相同直接跳过。
- **LSPosed 手动安装**：不在自动安装/自动补装清单内，避免与 HMA 隐藏规则冲突（HMA 模板已移除 `org.lsposed.manager`）；面板仍可显示并打开已装的 LSPosed 管理器。
- **GitHub Actions 自动同步**：每小时检查一次上游更新并把最新子模块提交到 `subs/`；推送形如 `v1.41` 的 tag 自动打包发布和生成 `update.json`。
- **开机接管**：开机脚本会恢复 Zygisk Next / LSPosed 的 `module.prop`、补跑它们被隐藏后的脚本，并重新写入 SUSFS 配置，重启后隐藏环境自动生效。

---

## 目录结构

```
.
├── src/                     主模块源码
│   ├── module.prop          模块信息 + updateJson
│   ├── customize.sh         刷入脚本（音量键选安装方式、只装面板与配置）
│   ├── lib.sh               配置公共库（HMA/Zygisk/SUSFS 配置写入、子模块下载工具）
│   ├── action.sh            「执行」按钮：重跑全部自动配置
│   ├── post-fs-data.sh      开机接管：恢复 Zygisk Next / LSPosed 并补跑脚本
│   ├── service.sh           开机接管被隐藏模块的 service 脚本
│   ├── boot-completed.sh    开机补跑 SUSFS boot-completed 并重新应用配置
│   ├── bin/hub.sh           面板后端：状态、开关、打开、配置读写、更新与安装
│   ├── webroot/index.html   面板界面（模块 / 全部配置）
│   ├── webroot/bg.jpg       面板背景图
│   └── payload/
│       ├── config/          写入各子模块的配置文件
│       ├── autoconfig.sh    附加自动配置（MT 管理器 / FinaSU 功能页）
│       └── ksu_umount_off.sh
├── subs/                    子模块包与更新清单（唯一的子模块存放处）
│   ├── manifest.json        面板与刷入脚本检测/下载用的清单
│   └── *.zip                9 个子模块包（LSPosed 走手动刷入）
├── tools/
│   ├── build_zip.py         打包主模块 ZIP（ZIP_STORED、固定时间戳）
│   ├── make_github_update.py 生成 update.json 并写 module.prop 的 updateJson
│   ├── sync_subs.py         同步子模块并生成 subs/manifest.json
│   └── README-github-update.md 更新源与发版流程详细说明
├── .github/workflows/
│   ├── release.yml          打 tag 自动打包发布
│   └── sync-subs.yml        定时/手动/包变化时同步子模块
├── update.json              主包更新源
└── README.md
```

---

## 安装

1. 从 [Releases](https://github.com/Foundcodep/hidehub/releases) 下载最新 `hidehub-vX.Y.zip`。
2. 在 KernelSU / SukiSU / Magisk 管理器里刷入。
3. 刷入时会提示选择安装方式（15 秒内按键，不按则自动判断）：

   | 按键 | 方式 | 行为 |
   |---|---|---|
   | 音量上键 ↑ | 全新安装 | 清空 `/data/adb` 旧残留（只保留 `ksud` / `ksu` / `magisk` / `ap` / `apd` / `metamodule` / `dsh-ksu-bridge` 与当前安装目录） |
   | 音量下键 ↓ | 覆盖安装 | 只覆盖本模块，保留现有配置与其它模块 |
   | 不按键 | 自动判断 | `/data/adb` 里有本模块痕迹 → 覆盖安装，否则全新安装 |

4. 脚本只安装面板与写入配置（HMA、Zygisk Next、FuseHide、内核特性、SUSFS 等），然后重启手机。
5. 打开面板 →「模块」页的「子模块待处理」区 → 顶部「USB调试」旁「加速」胶囊测速选加速器 → 点「安装 / 全部安装 / 更新」：
   - 未安装 → 安装
   - 已装同名模块且版本较旧 → 提示更新
   - 版本相同或已装版本更高 → 跳过，不动
6. **LSPosed 需要时手动刷入**；装好后面板仍会显示 LSPosed 卡片并可直接打开管理器。
7. NoMount 元模块会在子模块列表最后安装，装完自动创建 `/data/adb/metamodule -> /data/adb/modules/nomount` 并保持管理器可见。

> 安装方式结果写入 `/data/adb/hidehub/install_type`（`fresh` / `overwrite`），日志在 `/data/adb/hidehub/install.log`。

---

## 面板

从管理器模块卡片打开面板，底部两个页签：

### 模块

- 顶部状态：Root、管理器、组件启用数、各模块是否最新、USB 调试、加速（测速入口）。
- 「子模块」区：**列出全部未安装 / 可更新的子模块**。未安装 → 「下载」；已装且版本较旧 → 「更新」；版本相同或更高 → 不显示。支持一键「全部下载（N）」「全部更新（N）」，逐个下载并交给管理器安装；**全部子模块都装好且是最新时，整块自动隐藏**。
- 首次打开先用本地缓存与 `status.json` 快照渲染，所有耗时操作（状态汇总、配置读取、子模块清单、测速、更新检测）都在后台任务里跑，界面不会被同步桥接阻塞。
- 每个子模块一张卡片：状态、版本、App 是否安装、HMA 规则条数、Zygisk 运行状态、待重启提示；可打开 App / WebUI、开关模块、卸载、执行。
- 顶部「更新」胶囊：
  - 有可更新模块时点开列表，点卡片即可更新
  - 「已是最新」也可点击复查；本地缓存超过 10 分钟会自动后台复查
  - 更新流程：拉版本 → 比 `versionCode`，相同直接跳过 → 下载（镜像优先）→ 交给 `ksud` / `magisk` / `apd` 安装 → 弹窗实时显示安装输出 → 重启生效
  - 失败时会显示完整安装输出；若被元模块拦截（`Metamodule installation blocked`），会提示先重启手机

### 全部配置

- 修改：Zygisk Next（排除列表策略 / 内存隐藏 / 链接器）、SUSFS 全部开关与列表、内核特性（KernelSU 预设 / 通用预设）、管理器识别、Kill UID 包名、FuseHide 包名
- 按钮：重新读取、仅应用、保存并应用
- HMA：卡片里可「重新导入包内 HMA 规则」「打开 HMA App」
- 底部：全部重配（重导 HMA 规则 + 重写全部配置，不重装子模块）、重启设备

---

## 子模块

| 模块 | id | 当前版本 | 更新来源 |
|---|---|---|---|
| Zygisk Next | `zygisksu` | 1.5.4 (905) | 自带 `updateJson` |
| HMA-OSS UID | `hma_oss_zygisk` | 7.7 (future-d841bca6) | GitHub Release 源 `Muzhe2110/HMA-OSS-UID` |
| Zygisk - FuseHide | `zygisk_fusehide` | 1.250 (250) | 自带 `updateJson` |
| LKM SUSFS 管理器 | `susfs_allinone` | 1.3.5 (27) | 自带 `updateJson` |
| SUSFS Guard (LKM) | `susfs_guard_lkm` | v2.4.0-r9 | GitHub Release 源 `inforcqb/susfs4ksu-lkm`（prerelease 也识别） |
| fgetpriority-next | `fgetpriority-next` | v0.0.18 (18) | 自带 `updateJson` |
| 充电加速 | `UFCS` | 1.0 (1) | 无上游更新源，手动替换 `subs/UFCS.zip` |
| DSH Root Bridge | `dsh-ksu-bridge` | v3.19.0 | 自带 `updateJson` |
| NoMount（元模块） | `nomount` | v2.4.1 (900) | 自带 `updateJson`，最后安装、始终可见 |

### 子模块如何保持最新

三层保障：

1. **GitHub Actions 定时同步**（`.github/workflows/sync-subs.yml`）
   - 每小时第 17 分钟运行，也可在 Actions 页面手动 Run workflow。
   - 读取 `subs/` 里每个 zip 的 `module.prop`：有 `updateJson` 的查上游，登记在 `tools/sync_subs.py` `RELEASE_SOURCES` 的读 GitHub Release，有新版就下载并校验 ZIP 与 `id`，然后重写 `subs/manifest.json` 并提交回 `main`。
2. **手机安装 / 面板「执行」**
   - `lib.sh` 拉 `subs/manifest.json`，比本地缓存新就下载；下载后再用 zip 自带 `updateJson` 直查一次上游（`ain_refresh_sub_direct`），有更新立刻替换。
   - 下载**直连优先**，默认不走任何镜像加速（手机有代理/能直连 GitHub 时最快）。只直连失败，且 `src/payload/config/subs.conf` 里 `mirror=1` 时，才回退 `jsDelivr` / `ghproxy.net` / `gh-proxy.com` / `ghfast.top`。
   - 下载校验 ZIP 完整性与 `module.prop` 的 `id`。
3. **面板检测更新**
   - 先查模块自带 `updateJson`，再用 `subs/manifest.json` 兜底；同版本跳过；有更新可一键下载安装。

手动更新没有更新源的模块：把新版 zip 覆盖到 `subs/` 同名文件（如 `subs/UFCS.zip`）并提交，`push` 会触发重新生成清单，之后手机检测/安装即可拿到新版。

---

## 更新源与下载通道

### GitHub 下载加速器

- 面板：**全部配置 → GitHub 下载加速**，点「测速」逐个测（直连 / ghproxy.net / gh-proxy.com / ghfast.top / jsDelivr），
  结果里显示耗时（ms）和速度（KB/s），点「选用」再点「保存并应用」即可生效。
- 配置项（`src/payload/config/subs.conf`）：
  - `mirror_prefix=`：选中的加速器前缀（如 `https://ghproxy.net/`）；留空 = 直连
  - `mirror=0|1`：未选加速器时，是否在直连失败后自动回退默认镜像（默认 0）
- 生效范围：面板更新检测（`hub.sh`）、下载更新包、刷入时拉取子模块（`lib.sh`）、面板自动补装子模块。
  选定加速器后一律「加速器优先 → 直连兜底」；测速时只要求能下到内容即算可用。


- 子模块/清单下载默认**直连 GitHub**；镜像加速由 `src/payload/config/subs.conf` 的 `mirror` 控制：`0`（默认）=只直连，`1`=直连失败后回退镜像（jsDelivr / ghproxy / gh-proxy / ghfast）。

- 主包更新走 `src/module.prop` 的 `updateJson`：

  ```
  updateJson=https://github.com/Foundcodep/hidehub/releases/latest/download/update.json
  ```

- Release 里的 `update.json`：

  ```json
  {
    "version": "1.40",
    "versionCode": 140,
    "zipUrl": "https://github.com/Foundcodep/hidehub/releases/download/v1.40/hidehub-v1.40.zip"
  }
  ```

- `subs/manifest.json` 记录每个子模块的 `id`、`name`、`version`、`versionCode`、`file`、`url`、`source`，供面板和安装脚本使用。
- 主包 asset 用 ASCII 文件名（`hidehub-vX.Y.zip`），避免中文文件名在 GitHub 上传接口里出问题。

---

## 发版流程

1. 修改 `src/module.prop` 的 `version` 与 `versionCode`（`versionCode` 必须递增）。
2. 提交并推送 `main`。
3. 打 tag 并推送，GitHub Actions 会自动打包、生成 `update.json` 并创建 Release：

   ```bash
   git tag v1.41
   git push origin v1.41
   ```

4. 手机面板「更新」即可看到新版本，点更新直接下载并由管理器安装，重启生效。

手工方式（不跑 Actions）：

```bash
python3 tools/build_zip.py --src src --out "hidehub-v1.41.zip"
python3 tools/make_github_update.py --repo Foundcodep/hidehub --tag v1.41 \
    --zip "hidehub-v1.41.zip" --out update.json
```

把 `hidehub-v1.41.zip` 与 `update.json` 上传到同一个 Release（tag 与 `--tag` 一致）。

同步子模块（本地有改动时）：

```bash
export GITHUB_TOKEN=你的 token
python3 tools/sync_subs.py           # 检测 + 下载 + 写 manifest
python3 tools/sync_subs.py --check   # 只看报告
```

---

## 注意事项

- **元模块待重启会拦截安装**：NoMount 有待生效变更时 `ksud` 会返回 `Metamodule installation blocked`，此时先重启手机再更新/安装其它模块。
- **刷入会关闭 USB 调试 / 开发者选项**（可在面板里开回来）。
- 刷入会隐藏子模块的 `module.prop`（只保留面板和 Zygisk Next 可见；NoMount 作为元模块始终可见）；开机时 `post-fs-data.sh` 会临时恢复 LSPosed 与 Zygisk Next 以便其脚本执行。
- HMA 规则使用包内 `src/payload/config/hma_config.json`（酷安@KNJ蛙 模板）；刷入时按指纹判断，指纹相同保留手改，指纹不同自动备份旧配置后覆盖。
- 面板优先通过管理器 WebUI 接口执行命令；接口被限制时回退到 `webroot/status.json` 快照显示，只读不可操作。

---

## 致谢

- Zygisk Next、LSPosed：LSPosed Developers
- HMA-OSS UID：frknkrc44 & Moderate-Qi（[Muzhe2110/HMA-OSS-UID](https://github.com/Muzhe2110/HMA-OSS-UID) 打包发布）
- FuseHide：XiaoTong6666
- LKM SUSFS 管理器：1stDawn / inforcqb / sidex15 & simonpunk
- SUSFS Guard (LKM)：inforcqb（[inforcqb/susfs4ksu-lkm](https://github.com/inforcqb/susfs4ksu-lkm)）
- fgetpriority-next：xx, frknkrc44, chenen-droid
- NoMount：maxsteeel
- DSH Root Bridge：渣男（KunLunZhu）
- 充电加速（UFCS）：滑稽/RTX5090FE

各子模块遵循其自身的开源许可，版权归原作者所有。
