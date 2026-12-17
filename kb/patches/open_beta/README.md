# Open Beta 汉化补丁制作与分阶段发布工作流

> **注意**：**Open Beta** 将作为独立游戏客户端安装在 Steam 库中，与 **旧公测**（`D:\SteamLibrary\steamapps\common\NoRestForTheWicked`）共存，切勿混用目录。

## 上线前准备验证

随时可运行自动化回归测试套件（覆盖纯英文熔断、过期热修拦截、多义词 `Free` 隔离、长文本变更保护、5 类结构性 QA 陷阱与旧公测历史问题分离）：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\run_self_tests.ps1
```

## 第一步：客户端预检（下载完成后立即执行）

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\check_open_beta_compat.ps1 -GameDir "<Open Beta 客户端目录>"
```

几秒内即可确认：
- Open Beta 的 Unity 版本、Bundle 数量及 `LocalizedMessage` 是否为 `english_only`；
- `resources.assets` 是否仍内置 `NotoSerifSC` 字体（若已裁剪，Mod 会自动加载旧公测备份字体）；
- 安装 MelonLoader 并首启一次后，全部 6 个 Hook 目标与 `TMP_FontAsset.CreateFontAsset` 签名是否完好。

## 第二步：提取、匹配、分批与生成第一版（Day-0）补丁

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\run_open_beta_pipeline.ps1 -OpenBetaDir "<Open Beta 客户端目录>"
```

脚本执行顺序：
1. `ExtractLocalization.exe --min-count 1000`：Level-1 TypeTree 识别（**无需 `SimplifiedChinese` 字段存在即可提取纯英文客户端**）；若提取数低于 1000 条立即报错终止，绝不产出空补丁。
2. `DiffAndMatch.exe`：六级分类输出 `work/auto_matched.jsonl`、`work/to_translate.jsonl`、`work/to_translate.tsv`；若旧热修 `overrides.jsonl` 英文已改，过期译文仅保留在 `prev_override_zh_cn` 作参考，绝不自动复用。
3. `ExportBatches.exe`：按 `P1_UI_SYSTEM` → `P2_GEAR_SKILLS` → `P3_QUEST_DIALOG` → `P4_LORE_OTHER` 导出上下文批次至 `work/batches/`。
3b. `UpdateNotebook.exe`：自动把多义词、短词、`needsReview.*` 键（以及 AI 标 `"uncertain":true` 或游戏内 `untranslated_runtime.log` 捕获项）汇入 **拿不准小本本** `review_notebook.md` / `review_notebook.tsv`，并按 ID 与 Bundle 来源自动标注**很可能出现的位置**。
4. `MergePatch.exe`：生成 Schema v2 的 `output/runtime_patch.json`（含 `by_id`、无歧义 `by_en` 与显式 `untranslated_ids`；`LocalizedTextAsset` 仅在英文原文一字不差时才复用旧中文，否则保留新版英文）。
5. `ValidatePatch.exe`：强制阻断任何新增/人工译文中的结构性错误（占位符多重集计数、`[action_dodge]`/`[!s...]` 宏、富文本嵌套顺序、`<%g ... | ... %>`）与严格词汇表冲突，旧公测历史遗留问题单独归档于 `legacy_issues`，不误拦首日发布。

## 第三步：部署与分阶段发布策略

| 阶段 | 内容范围 | 操作 |
| --- | --- | --- |
| **第一版（开服即发）** | 仅包含高置信度自动复用条目（未译新词严格保留英文、禁用 `by_en` 误兜底） | 运行 `deploy_to_game.ps1 -TargetGameDir "<Open Beta 目录>"` |
| **第二版** | 优先完成 `work/batches/batch_*_P1_*`（菜单/UI/提示）与 `P2_*`（装备/词条/技能） | 写入 `overrides/overrides.jsonl` -> 重合并校验 -> 按 `F9` 热重载 |
| **第三版** | 补齐 `P3_*`（剧情/NPC/任务）与 `P4_*`（文献/其他）及 `untranslated_runtime.log` 漏词 | 同上 |
| **后续热修** | Open Beta 任意小更新 | 直接重跑第二步脚本，过期热修会被自动拦截进 `stale_rejected.json` |
