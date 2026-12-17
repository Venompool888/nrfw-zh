# Open Beta 汉化补丁制作工作流（12 月 18 日 03:00 布里斯班时间）

> **注意**：**Open Beta** 将作为独立游戏客户端安装在 Steam 库中，与 **旧公测**（`D:\SteamLibrary\steamapps\common\NoRestForTheWicked`）共存，切勿混用目录。

## 第一步：提取 Open Beta 文本并生成 Day-0 补丁

Open Beta 下载完成后，在项目根目录执行：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\run_open_beta_pipeline.ps1 -OpenBetaDir "<Open Beta 客户端目录>"
```

脚本会自动完成以下 5 步：
1. `ExtractLocalization.exe`：从 Open Beta 客户端提取全部 `LocalizedMessage`、`LocalizedTextAsset` 等文本到 `kb/patches/open_beta/extracted/`。
2. `DiffAndMatch.exe`：按 `overrides.jsonl` -> 旧公测主库 -> TM -> 模糊匹配 -> 全新文本 进行六级分类，输出 `work/auto_matched.jsonl`、`work/to_translate.jsonl`、`work/to_translate.tsv` 与 `work/diff_summary.md`。
3. `ExportBatches.exe`：将待译条目按 `category` 与 `id` 顺序导出到 `work/batches/`，每批附带旧公测同任务上下文（`context_neighbors`）与命中的专有词汇（`glossary_in_batch`）。
4. `MergePatch.exe`：立即将 `auto_matched.jsonl` + `overrides.jsonl` 合并生成 **Day-0 可用补丁** `output/runtime_patch.json`（在翻译新增内容前即可先让 90%+ 旧内容以中文显示）。
5. `ValidatePatch.exe`：运行占位符、富文本标签与词汇表一致性 QA 检查，输出 `output/qa_report.json`。

## 第二步：部署 MelonLoader 运行时补丁 Mod（推荐）

Open Beta 客户端装好 MelonLoader v0.7.x 并首次启动一次后，运行：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\mod\deploy_to_game.ps1 -TargetGameDir "<Open Beta 客户端目录>"
```

该脚本会将以下文件部署到 Open Beta 目录：
- `Mods/NRFWChinesePatch.dll`（动态拦截 `LocalizedMessage` / `LocalizedTextAsset`，强制简体中文字体回退，并注入从旧公测备份的 `NotoSerifSC-Regular.otf` 兜底防止方块字 `□□□`）
- `UserData/NRFWChinesePatch/runtime_patch.json`
- `UserData/NRFWChinesePatch/fonts/NotoSerifSC-*.otf`

### 游戏内快捷键
- **`F9`**：热重载 `runtime_patch.json`，修改译文后无需重启游戏即可立即生效。
- **`F10`**：开关“运行时漏网文本捕获器”，开启时任何未命中字典的文本都会去重记录到 `UserData/NRFWChinesePatch/untranslated_runtime.log`。

## 第三步：翻译新增文本与应对 Open Beta 热修

1. 使用 `work/batches/PROMPT_TEMPLATE.md` 配合各 `batch_XXX_*.json` 完成新增/修改条目翻译（或在 `work/to_translate.tsv` 审校），将定稿 JSONL 保存到 `overrides/overrides.jsonl`。
2. 重新合并与校验：

```powershell
.\tools\bin\MergePatch.exe `
  --auto .\kb\patches\open_beta\work\auto_matched.jsonl `
  --overrides .\kb\patches\open_beta\overrides\overrides.jsonl `
  --text-assets .\kb\old_beta\localized_text_assets.json `
  --out-jsonl .\kb\patches\open_beta\output\merged_patch.jsonl `
  --out-runtime .\kb\patches\open_beta\output\runtime_patch.json

.\tools\bin\ValidatePatch.exe `
  --patch .\kb\patches\open_beta\output\merged_patch.jsonl `
  --glossary .\kb\glossary\glossary.json `
  --out-report .\kb\patches\open_beta\output\qa_report.json
```

3. 再次运行 `deploy_to_game.ps1`（或在游戏里直接复制 `runtime_patch.json` 并按 `F9` 热重载）。
4. **若 Open Beta 发布热修（Hotfix）**：直接重跑第一步 `run_open_beta_pipeline.ps1`，已写入 `overrides/overrides.jsonl` 的译文会自动标为 `PREV_OPEN_BETA_OVERRIDE` 直接继承，只处理热修新变动的极少数条目。
