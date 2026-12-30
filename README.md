# 一键隐藏（KernelSU 模块）

一键隐藏的 GitHub 发布仓库，用于向手机面板提供更新源。

## 更新源

- `update.json`：https://github.com/Foundcodep/333/releases/latest/download/update.json
- 手机模块 `module.prop` 里已写入该 `updateJson`，面板顶部「更新」胶囊会自动检测。

## 发版流程

1. 修改 `src/module.prop` 的 `version` 与 `versionCode`（递增）。
2. 推送形如 `v1.34` 的 tag，Actions 会自动打包并创建 Release：

   ```bash
   git tag v1.34
   git push origin v1.34
   ```

工作流见 `.github/workflows/release.yml`，打包脚本在 `tools/`。
