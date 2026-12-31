# 更新源：OpenList + GitHub Actions

模块 1.48 起，主模块和 10 个子模块统一从 OpenList 下载。GitHub 只负责：

1. 保存源码、子模块 ZIP 和更新清单备份；
2. 定时查询各上游 GitHub 更新；
3. 用 Actions 把主模块发布包、`update.json`、子模块和清单上传到 OpenList。

## 固定地址

```text
主模块 update.json
https://v6.52n.cc:8005/sd/hidehub/update.json

主模块 ZIP
https://v6.52n.cc:8005/sd/hidehub/hidehub-v1.59.zip

子模块清单
https://v6.52n.cc:8005/sd/hidehub/subs/manifest.json

子模块 ZIP
https://v6.52n.cc:8005/sd/hidehub/subs/UFCS.zip
```

这些地址来自 OpenList 的永久公开分享（分享 ID `hidehub`）。安卓端只发 GET，不需要 OpenList 账号或 Token。

## OpenList 侧配置（当前已完成）

- 登录普通账号，在账号基础路径下创建 `hidehub` 与 `hidehub/subs`。
- 用创建分享接口，把基础路径下的真实目录共享为永久、无密码、无次数限制的 `id=hidehub` 分享：

  ```json
  POST /api/share/create
  {"id":"hidehub","files":["/飞牛/隐藏模块/hidehub"],"expires":null,"pwd":"","max_accessed":0,"disabled":false}
  ```

  `/飞牛/隐藏模块` 是该账号在 OpenList 里的基础路径；接口里的相对路径仍然用 `/hidehub`。分享 ID 固定后，覆盖分享目录中的文件即可更新，无需重建分享。
- 当前实例关闭了匿名访客访问（`Guest user is disabled`），所以不要依赖 `/d/hidehub/update.json` 公开直链；公开分享入口 `/sd/hidehub/...` 不依赖访客登录。
- 测试：

  ```bash
  curl -fL https://v6.52n.cc:8005/sd/hidehub/update.json
  curl -fL https://v6.52n.cc:8005/sd/hidehub/subs/manifest.json
  ```

## GitHub Secrets（一次配置）

仓库 `Settings → Secrets and variables → Actions → New repository secret`：

| Name | 必需 | 内容 |
|---|---|---|
| `OPENLIST_USERNAME` | 是 | 能写该 OpenList 目录的账号 |
| `OPENLIST_PASSWORD` | 是 | 对应密码 |
| `OPENLIST_URL` | 否 | 默认 `https://v6.52n.cc:8005` |
| `OPENLIST_SHARE_URL` | 否 | 默认 `https://v6.52n.cc:8005/sd/hidehub` |

账号密码只放 Secrets；工作流运行时临时登录获取 JWT，不写入仓库。建议新建仅用于上传的子账号，并将基础路径设为隐藏模块所在目录。

## 上传工具

`tools/upload_openlist.py` 负责登录、建目录、逐个 PUT 文件和匿名回读校验，任何校验失败都会以非零状态退出，避免 Actions 假成功。

```bash
export OPENLIST_URL='https://v6.52n.cc:8005'
export OPENLIST_USERNAME='UPLOAD_USER'
export OPENLIST_PASSWORD='UPLOAD_PASSWORD'

python3 tools/upload_openlist.py \
  --target-dir /hidehub \
  --public-base https://v6.52n.cc:8005/sd/hidehub \
  --share-root /hidehub \
  update.json hidehub-v1.59.zip
```

- `--target-dir`：OpenList API 路径，相对账号 BasePath。
- `--share-root`：公开分享在 OpenList VFS 里指向的实际路径；与 `--target-dir` 的关系用于拼出匿名校验 URL。
- 也可用 `OPENLIST_TOKEN` 代替用户名密码（本地调试用；Actions 使用用户名密码）。
- Python 标准库实现，无第三方依赖；默认开启 TLS 证书校验。

## 子模块自动同步

`.github/workflows/sync-subs.yml`：

- 每小时 UTC 第 17 分钟运行；也可手动 Run workflow。
- 手动运行时勾选 `full_sync`，会重新上传 `subs/` 下全部 ZIP（用于修复 NAS 缺文件）。
- 正常流程：
  1. `python3 tools/sync_subs.py --base-url "$OPENLIST_SHARE_URL/subs/"` 查询上游、下载有更新的 ZIP，生成 `manifest.json`；已有包用 `module.prop` 的 `id`、ZIP 校验保证正确。
  2. 只收集本次变化的 ZIP，加上 `manifest.json`。
  3. `upload_openlist.py` 上传到 `/hidehub/subs`，匿名读取校验。
  4. 提交 `subs/` 变化回 `main`。

本地上传全部当前子模块（一次修复或首次迁移）：

```bash
python3 tools/sync_subs.py --offline --base-url \
  https://v6.52n.cc:8005/sd/hidehub/subs/
OPENLIST_USERNAME='UPLOAD_USER' OPENLIST_PASSWORD='UPLOAD_PASSWORD' \
python3 tools/upload_openlist.py --target-dir /hidehub/subs \
  --public-base https://v6.52n.cc:8005/sd/hidehub --share-root /hidehub \
  subs/manifest.json subs/*.zip
```

`--offline` 只使用 `subs/` 当前包重建清单，不查上游；正常以 Actions 同步结果为准。

## 主模块发版

1. 修改 `src/module.prop` 的 `version`、`versionCode`，构建并测试。
2. 提交并推送 `main`。
3. 打并推送 tag（例如 `v1.59`）。
4. `.github/workflows/release.yml` 自动：
   - 构建 `hidehub-v1.59.zip`；
   - 生成 `update.json`，`zipUrl` 指向 OpenList 固定地址；
   - 上传 ZIP 和 `update.json` 到 `/hidehub`，匿名校验；
   - 创建 GitHub Release 备份。

本地手工发版：

```bash
python3 tools/build_zip.py --src src --out hidehub-v1.59.zip
python3 tools/make_github_update.py --repo Foundcodep/hidehub --tag v1.59 \
  --zip hidehub-v1.59.zip \
  --zip-url https://v6.52n.cc:8005/sd/hidehub/hidehub-v1.59.zip \
  --out update.json
```

最后用 `upload_openlist.py` 上传两个文件。`module.prop` 的 `updateJson` 在仓库里已固定指向 OpenList，不需要改仓库地址，也不需要每次改 `update.json` 的地址。

## 安卓端行为

- `src/payload/config/subs.conf` 的 `manifest/base` 指向 OpenList 固定地址。
- `src/module.prop` 的 `updateJson` 指向 OpenList 固定地址。
- 主模块只检查自己的 `updateJson`；子模块安装、更新、检测都只读 OpenList 的 `subs/manifest.json`，不再查模块内残留的上游 GitHub `updateJson`。
- 下载校验 ZIP 完整性、`module.prop` 中的模块 id；`versionCode` 不大于当前版本时跳过安装。
- 批量安装逐个等待下载和安装器完成，显示进度和最终成功/跳过/失败列表；遇到异常中断的任务状态可自动识别并允许重试。
- 子模块清单、`hub.sh` 返回结果和 WebUI 都按固定顺序排序，**NoMount 始终最后**；避免元模块产生待重启标记后拦截其它子模块安装。
- `SingBox_For_Magisk`（A神奇的秘密）作为子模块纳入 `subs/` 和 OpenList 清单；主面板显示为模块卡片，管理器模块列表隐藏。其 `post-fs-data.sh` 与 `service.sh` 由 hidehub 开机接管，以保留 sing-box 后端、界面和服务。
- DSH Root Bridge（`dsh-ksu-bridge`）的 `module.prop` 也从管理器模块列表隐藏；面板卡片和 WebUI 仍可打开，root 桥接服务由 hidehub 的 `post-fs-data.sh` / `service.sh` 开机代跑，root 命令与加速功能保留。
- Ad Regulator MVP（`ADK_MVP`，去广告）通过自带 `updateJson` 自动跟踪 `Foundcodep/Ad-Regulator` 的 GitHub Release，ZIP 保存在 `subs/ADK_MVP.zip`。面板显示模块卡片，管理器模块列表隐藏，`service.sh` 由 hidehub 开机代跑，保留去广告引擎与 WebUI。
- Auroraのv8（`Aurora_clear`，清理）ZIP 保存在 `subs/Aurora_clear.zip`，自带 `updateJson` 指向 `pzpyyy/aurora`；面板显示 App 入口，管理器模块列表隐藏，`Aurora_timed` 后台服务由 hidehub 开机代跑。
- OP Gaming Core Enhancer（OPGCE，`cosa_injector`）ZIP 保存在 `subs/cosa_injector.zip`，没有上游 `updateJson`，需要手动更新；面板显示“执行”按钮，管理器列表隐藏，`service.sh` 由 hidehub 后台托管。
- 欧加真墓碑增强（`OFreezer_Tombstone_Optimizer`）ZIP 保存在 `subs/OFreezer_Tombstone_Optimizer.zip`，没有上游 `updateJson`，需要手动更新；面板显示 WebUI，管理器列表隐藏，`post-fs-data.sh` 与无限循环的 `service.sh` 由 hidehub 开机接管。
- **大包分段**：`SingBox_For_Magisk.zip` 约 76 MB，超过当前 OpenList 约 50 MB 的上传限制。完整 ZIP 留在 GitHub；`sync_subs.py` 在 Actions 运行时按 45 MB 切成 `.part.000`、`.part.001`，清单写入 `parts`、原始 `size` 和 `sha256`。Actions 只上传分段文件和清单，提交前删除临时分段；手机下载拼接后校验 SHA-256、ZIP 完整性和模块 id 再安装。
- 大包分段字段只在 ZIP 超过 45 MB 时生成。普通子模块仍使用单个 ZIP 地址，不改变现有下载行为。
- **旧版本清理**：`upload_openlist.py --prune-old` 在上传并校验全部文件后列出目标目录，删除当前清单/本次上传不再引用的旧 ZIP 与 `.part` 分段文件；同时保留 `manifest.json`、当前模块包和当前分段，仅影响 OpenList，不动 GitHub 的 Release 历史。
- 已删除 GitHub 加速、镜像测速和 `mirror_prefix` 配置；所有下载均直连 OpenList，不再改写 URL。
- 主包附带 `bin/curl`（Shell 包装器）和 `bin/curl-core`（精简静态 curl 8.11.1 + mbedTLS 3.6.2，约 900 KB），用于兼容 Android BusyBox 无法处理的 ECDSA P-384 证书。包装器补上 Android 系统 DNS 与系统 CA 路径；下载后仍由 Shell 校验 ZIP 和模块 id。
- curl 只编译 HTTP/HTTPS、TLS 与证书校验，不包含 FTP/SMTP 等协议和大型静态库。它以 musl 静态链接，可在 Android arm64 直接运行。
