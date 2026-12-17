# 《恶意不息》(No Rest for the Wicked) 汉化知识库与 Open Beta 补丁流水线

本项目用于在 **旧公测** 版本中全量提取《恶意不息》游戏文本并构建中英双语知识库、专有词汇表与字体备份，以便在 **12 月 18 日 03:00（布里斯班时间）独立客户端的纯英文 Open Beta** 上线后，第一时间完成高置信度原台词复用、分阶段增量翻译、严格结构化质检与 MelonLoader 运行时补丁部署。

> **版本名称严格区分**
> - **旧公测 (`kb/old_beta`)**：当前已安装的老测试/抢先体验客户端（`D:\SteamLibrary\steamapps\common\NoRestForTheWicked`），所有读取严格只读。
> - **Open Beta (`kb/patches/open_beta`)**：18 号上线的新独立测试客户端，两者在 Steam 中并存。

## 旧公测全量提取成果

[ExtractLocalization.cs](tools/src/ExtractLocalization.cs) 已扫描 `resources.assets`、`globalgamemanagers.assets` 与 `StreamingAssets/aa/StandaloneWindows64/*.bundle` 全量 11 个 AssetBundle（含 19.6 GB、4,154 个场景文件的 `world_scenes_all`）：

- **主文本 (`LocalizedMessage`)**：原始提取 **12,279** 条，按 `id` 去重后 **11,763** 条规范条目
  - 已汉化（英汉一一对应）：**11,198** 条
  - 旧公测中暂未翻译（预埋/未实装任务等）：**562** 条
  - 空原文占位：**3** 条；重复 ID 冲突：**0** 条
- **长文本资产 (`LocalizedTextAsset`)**：**2** 份（`privacyPolicy`、`termsOfService`，含英/简中/繁中）
- **遗留英文表 (`StringResourcesAsset`)**：**6,630** 条（存为 `kb/old_beta/string_resources_legacy.jsonl` 作审计参考）
- **无绑定字幕审计 (`SubtitleAnimator`)**：**156** 条（均已核实为编辑器占位符 `<color=red>No LocalizedMessage set!</color>`，无漏网台词）
- **官方中文字体备份 (`kb/old_beta/fonts/`)**：已提取 `NotoSerifSC-Regular.otf`（10.23 MB）与 `NotoSerifSC-Bold.otf`（10.35 MB）
- **核心词汇表 (`kb/glossary/glossary.json`)**：已核对 **108** 条官方固定译名（含“塞利姆”“灾疠”“圣城”“圣地岛”“无声者”“不言者”等）。

## 目录速查

- **旧公测双语对照总表（Excel 直开）**：`kb/old_beta/bilingual_en_zh.tsv`
- **旧公测规范化主库（JSONL）**：`kb/old_beta/localized_messages.jsonl`
- **旧公测官方简中字体备份**：`kb/old_beta/fonts/NotoSerifSC-Regular.otf`、`NotoSerifSC-Bold.otf`
- **翻译记忆索引（TM）**：`kb/tm/tm_by_id.json`、`kb/tm/tm_by_en_exact.json`、`kb/tm/tm_by_en_norm.json`
- **《恶意不息》专有词汇表与风格规范**：`kb/glossary/glossary.json` / `glossary.tsv` / `glossary.md`、`kb/glossary/style_guide.md`
- **知识库 Schema 说明**：`kb/schema/kb_schema.md`
- **Open Beta 作业目录与分阶段发布指南**：`kb/patches/open_beta/README.md`
- **MelonLoader 运行时汉化 Mod**：`mod/src/NRFWChinesePatch.cs` -> `mod/dist/NRFWChinesePatch.dll`（v1.1.0）

## Open Beta 上线后一键流程

1. **客户端预检（3 秒确认纯英文 Schema、字体与 Mod Hook 兼容性）**：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\check_open_beta_compat.ps1 -GameDir "<Open Beta 客户端目录>"
```

2. **全量提取（兼容纯英文裁剪字段 + `--min-count 1000` 熔断）+ 匹配 + 优先级分批 + Day-0 补丁**：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\run_open_beta_pipeline.ps1 -OpenBetaDir "<Open Beta 客户端目录>"
```

3. **部署第一版（Day-0 高置信度复用）补丁到 Open Beta 客户端**：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\mod\deploy_to_game.ps1 -TargetGameDir "<Open Beta 客户端目录>"
```

4. **分阶段迭代翻译与热修（Hotfix）维护**：
   - **第二版**：优先翻译 `work/batches/` 中 `P1_UI_SYSTEM`（菜单/设置/提示）与 `P2_GEAR_SKILLS`（装备/词条/技能）批次；
   - **第三版**：补齐 `P3_QUEST_DIALOG`（剧情/NPC/任务）与 `P4_LORE_OTHER`（文献/其他）；
   - **拿不准小本本**：多义词、短词、`needsReview.*` 键、AI 标 `"uncertain": true` 条目及运行时漏词会由 `UpdateNotebook.exe` 自动汇总至 `kb/patches/open_beta/review_notebook.md`（附推断实机位置与排查建议）；
   - 所有人工定稿写入 `kb/patches/open_beta/overrides/overrides.jsonl`（合并时强制校验 `id + en` 完全一致，任何过期热修条目自动拦截至 `stale_rejected.json`，绝不误复用）；
   - 游戏内按 **`F9`** 热重载 `runtime_patch.json`，按 **`F10`** 开关漏词捕获器 `untranslated_runtime.log`。

## 开发编译与回归测试

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\build_tools.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File .\mod\build_mod.ps1 -GameDir "D:\SteamLibrary\steamapps\common\NoRestForTheWicked"
powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\run_self_tests.ps1
```
