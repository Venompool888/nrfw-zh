---
name: nrfw-release-distribution
description: >-
  Release and distribute 《恶意不息 (No Rest for the Wicked)》 localization patch
  builds across domestic Quark Drive (夸克网盘永久链接) and overseas GitHub Release.
  Use when asked to release, publish, package for distribution, upload to Quark Drive,
  update the permanent share link, or cut a GitHub Release.
---

# NRFW Localization Patch Release & Distribution

本 Skill 为本仓库的跨 Agent（Codex / Antigravity）标准发版入口。完整流程与命令细则以根目录 [DISTRIBUTION.md](../../../DISTRIBUTION.md) 为准，每次发版前必须先读取该文档。

## 核心资产

- **权威发布手册**：[DISTRIBUTION.md](../../../DISTRIBUTION.md)
- **夸克目录打包脚本**：[tools/stage_quark_release.ps1](../../../tools/stage_quark_release.ps1)
- **永久公开夸克链接**：https://pan.quark.cn/s/41f4b68413eb
- **海外 GitHub Releases**：https://github.com/Venompool888/nrfw-zh/releases

## 执行检查清单

1. **构建与门禁**：更新 `kProxyVersion` → 运行 `tools/build_tools.ps1`、`tools/run_self_tests.ps1`、`mod/native_proxy/build_proxy.ps1`、`mod/package_standalone.ps1 -Version vX.Y.Z`（确认 `.zip` 仅含 8 个无脚本发布文件：含防错 PNG 与 `SteamDeck启动选项_点开复制.txt`，不含 `.bat`/`.sh`）→ 核对 `mod/dist/RELEASE_NOTES_vX.Y.Z.md` 的字节数与 SHA-256。
2. **生成夸克上传目录**：运行 `powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\stage_quark_release.ps1 -Version vX.Y.Z`（若 `version.dll` 与上一版完全一致，加 `-PrevDllCompatibleVersion v<上一版>`），确认顶级只有 `【第一步先点我】vX.Y.Z_傻瓜式安装说明书.pdf` 与 `点我下载_当前最新_vX.Y.Z/` 两项。
3. **更新国内夸克网盘（严禁更换分享链接）**：
   - 严格遵守 `quarkclouddrive` Skill 规则（每次对话首次调用前运行 `bash scripts/install.sh`、携带 `--session-input` 与 `--session-id`、不自动填充 `--parent-fid 0`、展示 `notice.text`、不暴露 FID/脚本路径）。
   - 读取 `mod/dist/quark_release_state.json`（缺失时用 `search --search-type dir --stdout-only` 定位），把共享根目录内的旧 2 项 `move` 进 `_已下架旧文件归档/v<旧版本>/`，再将新版 2 项 `upload` 到 `恶意不息_职业公测_汉化补丁/`。
   - 使用 `share-detail --url "https://pan.quark.cn/s/41f4b68413eb"` 逐层校验第 0～3 层全部目录与文件。确认 `01_` 图文区的 6 个文件包含固定的 `[极度易错必看]不要放进这个 NoRestForTheWicked_Data 目录里面.png`，并回写 `mod/dist/quark_release_state.json`。
4. **发布海外 GitHub Release**：更新 `README.md` → `git commit` & `git push origin main` → 推送带注释标签 `vX.Y.Z` → 通过 `gh release create` 或 GitHub Releases 网页上传 `.zip` 与 `RELEASE_NOTES_vX.Y.Z.md`。
5. **输出发版汇总**：汇报校验/SHA-256/各层核验结果，并提供国内外玩家公告与 B 站简介/置顶评论模板（按 [DISTRIBUTION.md](../../../DISTRIBUTION.md) Step 5）。

## 不可妥协红线

- **绝不新建替代分享链接**：国内渠道永远使用 `https://pan.quark.cn/s/41f4b68413eb`，只能归档替换内部文件。
- **绝不留残余或冲突文件**：必须先把旧版 2 项移入 `_已下架旧文件归档/` 再上传新版，确保第 1 层永远只有 1 份说明书 + 1 个文件夹。
- **绝不入库敏感状态或二进制产物**：`mod/dist/`（含 `quark_release_state.json`）禁止提交到 Git；对外文档与回复禁止泄露内部网盘 FID。
