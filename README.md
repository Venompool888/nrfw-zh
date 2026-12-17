# 《恶意不息》(No Rest for the Wicked) 汉化知识库与 Open Beta 补丁流水线

本项目用于在 **旧公测** 版本中全量提取《恶意不息》游戏文本并构建中英双语知识库、专有词汇表与字体备份，以便在 **12 月 18 日 03:00（布里斯班时间）独立客户端的纯英文 Open Beta** 上线后，第一时间完成原台词复用、增量批量翻译、术语一致性校验与 MelonLoader 运行时补丁部署。

> **版本名称严格区分**
> - **旧公测 (`kb/old_beta`)**：当前已安装的老测试/抢先体验客户端（`D:\SteamLibrary\steamapps\common\NoRestForTheWicked`），所有读取严格只读。
> - **Open Beta (`kb/patches/open_beta`)**：18 号上线的新独立测试客户端，两者在 Steam 中并存。

## 旧公测全量提取成果

[ExtractLocalization.cs](tools/src/ExtractLocalization.cs) 已扫描 `resources.assets`、`globalgamemanagers.assets` 与 `StreamingAssets/aa/StandaloneWindows64/*.bundle` 全量 11 个 AssetBundle（含 19.6 GB、4,154 个场景文件的 `world_scenes_all`）：

- **主文本 (`LocalizedMessage`)**：原始提取 **12,279** 条，按 `id` 去重后 **11,763** 条规范条目
  - 已汉化（英汉一一对应）：**11,198** 条
  - 旧公测中暂未翻译（预埋/未实装任务等）：**562** 条
  - 空原文占位：**3** 条
  - 重复 ID 冲突：**0** 条
- **长文本资产 (`LocalizedTextAsset`)**：**2** 份（`privacyPolicy`、`termsOfService`，含英/简中/繁中）
- **遗留英文表 (`StringResourcesAsset`)**：**6,630** 条（存为 `kb/old_beta/string_resources_legacy.jsonl` 作审计参考）
- **无绑定字幕审计 (`SubtitleAnimator`)**：**156** 条（均已核实为编辑器占位符 `<color=red>No LocalizedMessage set!</color>`，无漏网台词）
- **官方中文字体备份 (`kb/old_beta/fonts/`)**：已提取 `NotoSerifSC-Regular.otf`（10.73 MB）与 `NotoSerifSC-Bold.otf`（10.85 MB）
- **核心词汇表 (`kb/glossary/glossary.json`)**：已核对 **108** 条官方固定译名（含“塞利姆”“灾疠”“圣城”“圣地岛”“无声者”“不言者”等）。

## 目录速查

- **旧公测双语对照总表（Excel 直开）**：`kb/old_beta/bilingual_en_zh.tsv`
- **旧公测规范化主库（JSONL）**：`kb/old_beta/localized_messages.jsonl`
- **旧公测官方简中字体备份**：`kb/old_beta/fonts/NotoSerifSC-Regular.otf`、`NotoSerifSC-Bold.otf`
- **翻译记忆索引（TM）**：`kb/tm/tm_by_id.json`、`kb/tm/tm_by_en_exact.json`、`kb/tm/tm_by_en_norm.json`
- **《恶意不息》专有词汇表与风格规范**：`kb/glossary/glossary.json` / `glossary.tsv` / `glossary.md`、`kb/glossary/style_guide.md`
- **知识库 Schema 说明**：`kb/schema/kb_schema.md`
- **Open Beta 作业目录与说明**：`kb/patches/open_beta/README.md`
- **MelonLoader 运行时汉化 Mod**：`mod/src/NRFWChinesePatch.cs` -> `mod/dist/NRFWChinesePatch.dll`

## Open Beta 上线后一键流程

1. **提取 + 5 级匹配 + 上下文分批 + 生成 Day-0 可用补丁**（传入新客户端目录，或省略 `-OpenBetaDir` 自动探测）：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\run_open_beta_pipeline.ps1 -OpenBetaDir "<Open Beta 客户端目录>"
```

2. **部署 Day-0 补丁到 Open Beta 客户端**（先给 Open Beta 装好 MelonLoader 后执行，脚本会部署 `NRFWChinesePatch.dll`、`runtime_patch.json` 与备份字体）：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\mod\deploy_to_game.ps1 -TargetGameDir "<Open Beta 客户端目录>"
```

3. **翻译新增条目并迭代合并**：
   - 将 `kb/patches/open_beta/work/batches/batch_*.json` 配合 `PROMPT_TEMPLATE.md` 分批翻译，产出汇总后写入 `kb/patches/open_beta/overrides/overrides.jsonl`；
   - 重新运行 `MergePatch.exe` + `ValidatePatch.exe` 并再次 `deploy_to_game.ps1`（游戏内按 **`F9`** 热重载译文，按 **`F10`** 开关运行时漏网文本捕获 `untranslated_runtime.log`）。

如修改了 C# 源码，可重新编译：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\build_tools.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File .\mod\build_mod.ps1 -GameDir "D:\SteamLibrary\steamapps\common\NoRestForTheWicked"
```
