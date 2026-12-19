# 《恶意不息 (No Rest for the Wicked)》项目 Agent 约定 (AGENTS.md)

## 仓库结构与边界

- `kb/`：游戏文本知识库、词表 (`glossary`) 与 Open Beta 补丁数据（`overrides/overrides.jsonl` 受版本控制；`extracted/`、`work/`、`output/` 为可再生缓存）。
- `mod/`：独立原生 `version.dll` 代理 (`native_proxy/`)、图文模板 (`assets/`) 与打包/部署脚本 (`package_standalone.ps1`、`deploy_standalone.ps1`)。
- `tools/`：本地化提取、匹配、校验、自测与夸克发布整理脚本 (`stage_quark_release.ps1`)。
- **Git 忽略边界**：`mod/dist/` 已在 `.gitignore` 中忽略（含构建产物、发布包及本地网盘状态 `mod/dist/quark_release_state.json`），**严禁将二进制构建包或内部网盘 FID/Token 提交到 Git 仓库**。

## Windows PowerShell 环境约定

本机 `node`、`git`、`bash` 与 `gh` 位于用户本地目录；若终端默认 `PATH` 缺失，命令前先注入：

```powershell
$env:PATH = "$env:LOCALAPPDATA\Programs\nodejs;$env:LOCALAPPDATA\Programs\Git\cmd;$env:LOCALAPPDATA\Programs\Git\bin;$env:LOCALAPPDATA\Programs\gh\bin;" + $env:PATH
```

## 常用构建与自测入口

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\build_tools.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\run_self_tests.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File .\mod\native_proxy\build_proxy.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File .\mod\package_standalone.ps1 -Version vX.Y.Z
```

## 发版与分发规范（必读引用）

- **本地化审校与工程避坑经验**：凡涉及译文精校、剧情上下文审查、隐藏脱敏条目回填或构建打包排障，**先查阅 [kb/LOCALIZATION_LESSONS.md](kb/LOCALIZATION_LESSONS.md)**。
- **权威发布手册**：凡涉及版本打包发布、更新国内网盘或发布 GitHub Release，**必须先阅读并严格执行 [DISTRIBUTION.md](DISTRIBUTION.md)**。
- **项目级 Skill**：[.agents/skills/nrfw-release-distribution/SKILL.md](.agents/skills/nrfw-release-distribution/SKILL.md)（Codex 与 Antigravity 均可自动发现）。
- **分发渠道速查**：
  - 国内（夸克网盘唯一永久公开链接）：https://pan.quark.cn/s/41f4b68413eb （只替换共享目录内文件，**严禁新建分享链接**）
  - 海外（GitHub Releases）：https://github.com/Venompool888/nrfw-zh/releases
