# 一键隐藏（hidehub）

KernelSU / SukiSU / KernelSU Next / Magisk 系通用的「一体化隐藏环境」模块：一个面板统一管理 Zygisk Next、HMA-OSS UID、LKM SUSFS 管理器、SUSFS Guard (LKM)、Zygisk-FuseHide、fgetpriority-next、充电加速、DSH Root Bridge、Ad Regulator MVP（去广告）、Auroraのv8（Aurora_clear）、OP Gaming Core Enhancer（cosa_injector）、欧加真墓碑增强（OFreezer_Tombstone_Optimizer）、A神奇的秘密（SingBox_For_Magisk）和 NoMount 元模块，并自动写入它们的隐藏配置。LSPosed 不在自动安装清单里，需要时手动刷入（面板里仍会显示它的卡片并可直接打开管理器）。

- 当前版本：**1.59**（versionCode 159）
- 主包体积：约 **2.9 MB**（包含面板、配置和精简静态 curl；子模块仍在面板「子模块」区按需下载安装，LSPosed 需手动刷入）
- 主模块更新源：`https://v6.52n.cc:8005/sd/hidehub/update.json`
- 子模块清单：`https://v6.52n.cc:8005/sd/hidehub/subs/manifest.json`
- 最低要求：Android 10 (API 29)+，arm64 设备

---

## 特性

- **一个面板**：WebUI 里用卡片展示每个子模块的状态（启用/停用、App 是否安装、隐藏规则条数、Zygisk 是否运行、是否待重启），可打开模块自己的界面或 App、开关模块、执行 `action.sh`、卸载。
- **全部配置页**：在面板里直接编辑并重新应用全部配置——Zygisk Next、SUSFS 管理器、内核特性、FuseHide 包名、管理器识别、HMA 规则重载；可查看当前 OpenList 更新源。
- **OpenList 更新源**：主模块和子模块统一从自己的 OpenList 永久分享地址下载，不再需要手机直连 GitHub，也不使用任何第三方加速镜像。全部配置页显示当前主模块与子模块地址。
- **内置 HTTPS 回退**：附带 `bin/curl`（精简静态 curl 8.11.1 + mbedTLS 3.6.2，约 900 KB），自动使用 Android 系统 DNS 与 CA；手机 BusyBox 无法处理 NAS 的 ECDSA 证书时自动回退，下载过程仍由脚本校验 ZIP 完整性与模块 id。
- **安装时自选方式**：刷入时用音量键选择「全新安装（清空 /data/adb 旧残留）」或「覆盖安装（保留现有数据）」，15 秒不按键自动判断。
- **面板里装子模块**：刷入只装面板与配置。打开面板后「子模块」区列出全部子模块状态：未安装 → 安装，版本较旧 → 更新，版本相同 → 跳过；也可点「全部安装 / 更新」。
- **自动检测更新**：顶部「更新」胶囊检查所有子模块与主包，可一键下载并交给管理器安装（`ksud` / `magisk` / `apd`），**安装输出在面板弹窗里实时显示**；安装前先拉版本，版本相同直接跳过。
- **更新检测优化**：主包 `update.json` 与子模块清单并行拉取；复用页面刚加载的 5 分钟内子模块缓存；WebUI 空闲约 8 秒后在后台自动预检，缓存过期才复查，忙碌或刚点击时自动顺延，不阻塞首屏操作。
- **OpenList 旧包清理**：Actions 在子模块同步上传成功后启用 `--prune-old`，只删除 `subs/` 中当前清单不再引用的旧 ZIP 和分段文件，保留当前清单、当前模块包与主包；GitHub 历史版本仍可用于回滚。
- **临时下载**：主包和子模块更新包下载到 `/data/local/tmp/hidehub_updates/<模块>-<进程号>/`，不写入 `/sdcard/Download`；安装器退出后无论成功或失败都会自动删除临时目录和安装包。
- **LSPosed 手动安装**：不在自动安装/自动补装清单内，避免与 HMA 隐藏规则冲突（HMA 模板已移除 `org.lsposed.manager`）；面板仍可显示并打开已装的 LSPosed 管理器。
- **GitHub Actions 自动同步**：每小时检查一次上游更新，把最新子模块和清单上传到 OpenList 并提交到 `subs/`；推送形如 `v1.59` 的 tag 自动打包、上传主模块与 `update.json` 到 OpenList，同时创建 GitHub Release 备份。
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
│   └── *.zip                14 个子模块包（含 76 MB 的 A神奇的秘密，LSPosed 走手动刷入）
├── tools/
│   ├── build_zip.py         打包主模块 ZIP（ZIP_STORED、固定时间戳）
│   ├── make_github_update.py 生成 update.json 并写 module.prop 的 updateJson
│   ├── sync_subs.py         同步子模块并生成 subs/manifest.json
│   ├── upload_openlist.py   上传到 OpenList 并校验匿名公开下载
│   └── README-openlist.md   更新源、Secrets 与发版流程详细说明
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
5. 打开面板 →「模块」页的子模块区 → 点「下载安装 / 全部安装 / 全部更新」：
   - 未安装 → 下载后自动交给管理器刷入
   - 已装同名模块且版本较旧 → 提示更新
   - 版本相同或已装版本更高 → 跳过，不动
6. **LSPosed 需要时手动刷入**；装好后面板仍会显示 LSPosed 卡片并可直接打开管理器。
7. NoMount 元模块会在子模块列表最后安装，装完自动创建 `/data/adb/metamodule -> /data/adb/modules/nomount`；面板子模块区保留管理入口，管理器模块列表不显示它。

> 安装方式结果写入 `/data/adb/hidehub/install_type`（`fresh` / `overwrite`），日志在 `/data/adb/hidehub/install.log`。

---

## 面板

从管理器模块卡片打开面板，底部两个页签：

### 模块

- 顶部状态：Root、管理器、组件启用数、各模块是否最新、USB 调试。
- 「子模块」区：**列出全部未安装 / 可更新的子模块**。未安装 → 「下载安装」；已装且版本较旧 → 「更新」；版本相同或更高 → 不显示。支持一键「全部安装（N）」「全部更新（N）」，逐个下载并交给管理器安装，逐项显示下载、安装和最终成功/失败结果；**全部子模块都装好且是最新时，整块自动隐藏**。
- 首次打开先用本地缓存与 `status.json` 快照渲染，所有耗时操作（状态汇总、配置读取、子模块清单、更新检测）都在后台任务里跑，界面不会被同步桥接阻塞。
- 每个子模块一张卡片：状态、版本、App 是否安装、HMA 规则条数、Zygisk 运行状态、待重启提示；可打开 App / WebUI、开关模块、卸载、执行。
- 顶部「更新」胶囊：
  - 有可更新模块时点开列表，点卡片即可更新
  - 「已是最新」也可点击复查；本地缓存超过 10 分钟会自动后台复查
  - 更新流程：从 OpenList 更新清单拉版本 → 比 `versionCode`，相同直接跳过 → 从 OpenList 下载并校验 ZIP → 交给 `ksud` / `magisk` / `apd` 安装 → 弹窗实时显示安装输出 → 重启生效
  - 失败时会显示完整安装输出；若被元模块拦截（`Metamodule installation blocked`），会提示先重启手机

### 全部配置

- 修改：Zygisk Next（排除列表策略 / 内存隐藏 / 链接器）、SUSFS 全部开关与列表、内核特性（KernelSU 预设 / 通用预设）、管理器识别、FuseHide 包名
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
| DSH Root Bridge | `dsh-ksu-bridge` | v3.19.0 | 自带 `updateJson`；管理器模块列表隐藏，面板卡片保留，开机由 hidehub 接管 `post-fs-data.sh` / `service.sh` |
| Ad Regulator MVP（去广告） | `ADK_MVP` | v1.3.10 (13810) | 自带 `updateJson`（`Foundcodep/Ad-Regulator` Release）；面板内置卡片，管理器列表隐藏，服务由 hidehub 开机接管 |
| Auroraのv8（清理） | `Aurora_clear` | ꒰ঌ1238໒꒱ (20261238) | 自带 `updateJson`（`pzpyyy/aurora`）；面板显示 App 入口，管理器列表隐藏，`service.sh` 由 hidehub 开机接管 |
| OP Gaming Core Enhancer（OPGCE） | `cosa_injector` | 3.1.22 (30) | 手动维护 `subs/cosa_injector.zip`；面板显示执行按钮（`action.sh`），管理器列表隐藏，`service.sh` 由 hidehub 开机托管 |
| 欧加真墓碑增强 | `OFreezer_Tombstone_Optimizer` | v6.1 (10) | 手动维护 `subs/OFreezer_Tombstone_Optimizer.zip`；面板显示 WebUI，管理器列表隐藏，`post-fs-data.sh` / `service.sh` 由 hidehub 开机托管 |
| A神奇的秘密（SingBox_For_Magisk） | `SingBox_For_Magisk` | 20261227_reF1nd-eBPF (27) | 手动维护 `subs/SingBox_For_Magisk.zip`；面板内置卡片，管理器列表隐藏，开机由 hidehub 接管服务 |
| NoMount（元模块） | `nomount` | v2.4.1 (900) | 最后安装；保留面板子模块入口和管理器启动功能，管理器模块列表隐藏 |

面板展示、单个安装和「全部安装」都使用固定顺序：

`Zygisk Next → HMA-OSS UID → Zygisk-FuseHide → LKM SUSFS 管理器 → SUSFS Guard → fgetpriority-next → 充电加速 → DSH Root Bridge → Ad Regulator MVP（去广告） → Auroraのv8（清理） → OP Gaming Core Enhancer（OPGCE） → 欧加真墓碑增强 → A神奇的秘密 → NoMount`

NoMount 元模块始终排在最后，避免它产生“待重启”标记后拦截后续模块安装。OpenList 清单、后端 `hub.sh` 和 WebUI 都会按同一顺序排序。

### 子模块如何保持最新

两层保障：

1. **GitHub Actions 同步到 OpenList**（`.github/workflows/sync-subs.yml`）
   - 每小时第 17 分钟运行，也可在 Actions 页面手动 Run workflow。
   - 读取 `subs/` 里每个 zip 的 `module.prop`：有 `updateJson` 的查上游，登记在 `tools/sync_subs.py` `RELEASE_SOURCES` 的读 GitHub Release，有新版就下载并校验 ZIP 与 `id`。
   - 用 `tools/sync_subs.py` 生成地址全部指向 OpenList 的 `subs/manifest.json`，再用 `tools/upload_openlist.py` 上传变化的 ZIP 与清单到 NAS，并匿名回读校验；随后把清单和 ZIP 提交回 `main` 作为备份。
2. **手机安装 / 面板检测与更新**
   - `lib.sh` 与 `hub.sh` 拉 OpenList 的 `subs/manifest.json`，按 `versionCode` 检测和下载子模块；主模块只读 `module.prop` 中指向 OpenList 的 `updateJson`。
   - 子模块不再由手机查询各上游 GitHub Release/updateJson；OpenList 是唯一的安装与更新清单来源。下载校验 ZIP 完整性与 `module.prop` 的 `id`。
   - 同版本跳过；有更新可一键下载安装；批量安装逐个等待下载与刷入完成，并汇总成功、跳过与失败项。

手动更新没有更新源的模块：把新版 zip 覆盖到 `subs/` 同名文件（如 `subs/UFCS.zip`）并提交，`push` 会触发重新生成清单，之后手机检测/安装即可拿到新版。

---

## 更新源与下载通道

### OpenList 更新源

- `src/payload/config/subs.conf` 的 `manifest` 和 `base` 指向 `https://v6.52n.cc:8005/sd/hidehub/subs/`。
- `src/module.prop` 的 `updateJson` 指向 `https://v6.52n.cc:8005/sd/hidehub/update.json`。
- OpenList 后台匿名访客关闭，因此使用账号目录下的**永久公开分享**：分享 ID `hidehub`，目录为账号基础路径下的 `hidehub`。匿名读取入口是 `https://v6.52n.cc:8005/sd/hidehub/`；更新文件始终覆盖到同一位置，地址不变。
- GitHub Actions 使用仓库 Secrets `OPENLIST_URL`（可选）、`OPENLIST_SHARE_URL`（可选）、`OPENLIST_USERNAME`、`OPENLIST_PASSWORD` 登录并上传。不要把账号密码写入仓库文件。
- `SingBox_For_Magisk.zip` 单文件约 76 MB，超过当前 OpenList 约 50 MB 的直传限制。GitHub 保留完整 ZIP，Actions 运行时将其切成两个不超过 45 MB 的 `.part` 文件上传；公开清单记录 `parts` 和原 ZIP 的 `sha256`，手机下载后自动拼接、校验并安装。分段文件由 Actions 临时生成，不污染仓库历史。
- 当前 OpenList 页面显示版本 `v4.2.10`；服务实现的公开分享路径是 `/sd/<分享ID>/...`。NAS 上的 `hidehub/` 目录需与分享对象保持一致。

- 主包更新走 `src/module.prop` 的 `updateJson`：

  ```
  updateJson=https://v6.52n.cc:8005/sd/hidehub/update.json
  ```

- Release 里的 `update.json`：

  ```json
  {
    "version": "1.50",
    "versionCode": 149,
    "zipUrl": "https://v6.52n.cc:8005/sd/hidehub/hidehub-v1.59.zip"
  }
  ```

- `subs/manifest.json` 记录每个子模块的 `id`、`name`、`version`、`versionCode`、`file`、`url`、`source`，供面板和安装脚本使用。
- 主包 asset 用 ASCII 文件名（`hidehub-vX.Y.zip`），避免中文文件名在 GitHub 上传接口里出问题。

---

## 发版流程

1. 修改 `src/module.prop` 的 `version` 与 `versionCode`（`versionCode` 必须递增）。
2. 提交并推送 `main`。
3. 打 tag 并推送，GitHub Actions 会自动打包、生成指向 OpenList 的 `update.json`、上传主模块到 NAS，并创建 GitHub Release 备份：

   ```bash
   git tag v1.59
   git push origin v1.59
   ```

4. 手机面板「更新」即可看到新版本，点更新直接下载并由管理器安装，重启生效。

手工方式（不跑 Actions）：

```bash
python3 tools/build_zip.py --src src --out "hidehub-v1.59.zip"
python3 tools/make_github_update.py --repo Foundcodep/hidehub --tag v1.59 \
    --zip "hidehub-v1.59.zip" --zip-url "https://v6.52n.cc:8005/sd/hidehub/hidehub-v1.59.zip" \
    --out update.json
OPENLIST_USERNAME=你的上传账号 OPENLIST_PASSWORD=你的密码 \
python3 tools/upload_openlist.py --base-url https://v6.52n.cc:8005 \
    --target-dir /hidehub --public-base https://v6.52n.cc:8005/sd/hidehub \
    --share-root /hidehub hidehub-v1.59.zip update.json
```

`--zip-url` 让 GitHub Release 里的 `update.json` 也指向 OpenList。详细配置见 `tools/README-openlist.md`。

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
- 刷入会隐藏子模块的 `module.prop`（面板和 Zygisk Next 保持可见；NoMount 的 `module.prop` 也隐藏，但保留 `/data/adb/metamodule` 软链，面板子模块区仍能看到和更新它；A神奇的秘密、Ad Regulator MVP、Auroraのv8、OP Gaming Core Enhancer（OPGCE）、欧加真墓碑增强 与 DSH Root Bridge 隐藏管理器条目，但保留面板卡片、WebUI 和由 hidehub 接管的启动脚本，开机时 hidehub 会替它们执行 `post-fs-data.sh` / `service.sh`）；开机时 `post-fs-data.sh` 会临时恢复 LSPosed 与 Zygisk Next 以便其脚本执行。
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
