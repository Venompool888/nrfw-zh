# Open Beta 汉化补丁制作与分阶段发布工作流

> **注意**：**Open Beta** 将作为独立游戏客户端安装在 Steam 库中，与 **旧公测**（`D:\SteamLibrary\steamapps\common\NoRestForTheWicked`）共存，切勿混用目录。根据已确认的情报（详见 [intel_log.md](intel_log.md)），Open Beta 预计自带官方基础汉化包，本流水线同时支持 **官中体检/纠错/补漏/精校模式** 与 **纯英文回退模式**。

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
- 安装 MelonLoader 并首启一次后，检查 7 个 Hook 方法签名（包括 `GetText` 的两个重载）及接受字体路径的 `TMP_FontAsset.CreateFontAsset` 重载。

若缺少生成的程序集或抽样没有找到文本，脚本显示 `INCOMPLETE` 并返回 2。静态检查通过后，仍需进游戏确认职业面板显示“洞察”、中文没有方框且 F9 可重载。

## 第二步：提取、匹配、分批与生成第一版（Day-0）补丁

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\run_open_beta_pipeline.ps1 -OpenBetaDir "<Open Beta 客户端目录>"
```

脚本执行顺序：
1. `ExtractLocalization.exe --min-count 1000`：Level-1 TypeTree 识别（兼容 `multilingual` 官方基础汉化包与 `english_only` 纯英文客户端）；若提取数低于 1000 条立即报错终止，绝不产出空补丁。
2. `DiffAndMatch.exe` 先检查与当前英文一致的人工定稿，再检查词典锁定的独立标签（`GLOSSARY_EXACT`），随后比对旧公测基线与当前官中基础包：自动识别**英文已改但官中仍沿用旧译（`official_stale_after_en_change`）**、**英文未变但官中相对旧公测修改（`official_changed_from_old_beta`）**、**同英文译法分歧（`needs_proofread_divergence`）**及**残留英文/漏翻（`official_untranslated_en` / `needs_translation`）**，并在存在官中时产出 `work/official_cn_snapshot.jsonl` 与 `work/official_diff_from_old_beta.tsv`。
2b. 当检测到官中基础包时，自动对 `work/official_cn_snapshot.jsonl` 执行 `ValidatePatch.exe`，生成**官中体检报告** `output/official_cn_audit_report.json`（不阻断流水线，供第一时间定位官中结构性硬错、术语漂移与漏翻）。
3. `ExportBatches.exe` 按 P1 到 P4 导出至 `work/batches/`（保留 `official_zh_cn` 字段，并在 `batch_index.md` 中汇总每批的 `待译/漏翻`、`官中待精校` 与 `高危疑似错译` 数量）。`needsReview.ui.*` 和 `classes.*` 属于 P1，职业名称与说明在批次容量允许时成对导出。
3b. `UpdateNotebook.exe`：自动把多义词、短词、`needsReview.*` 键、英文已改官中未同步（`official_stale_en_changed`）、官中与旧译分歧（`official_diverged_from_tm`）（以及 AI 标 `"uncertain":true` 或游戏内 `untranslated_runtime.log` 捕获项）汇入 **拿不准小本本** `review_notebook.md` / `review_notebook.tsv`，并按 ID 与 Bundle 来源自动标注**很可能出现的位置**。
4. `MergePatch.exe` 生成候选文件 `output/runtime_patch.pending.json`，含 `by_id`、无歧义 `by_en` 与显式 `untranslated_ids`。`LocalizedTextAsset` 仅在英文原文一字不差时才复用旧中文。
5. `ValidatePatch.exe` 检查占位符、宏、富文本、性别标签及严格词汇表。锁定标签的错译会阻断发布，包括旧译和人工覆盖。其他历史问题记入 `legacy_issues`。通过后更新 `output/runtime_patch.json`（上一版保留为 `runtime_patch.previous.json`）；若存在官中基础包，还会额外通过 `--delta-only` 生成最小差量伴侣补丁 `output/runtime_patch_delta.json`（仅覆盖漏翻、锁定词、纠错与精校定稿）。失败时先查看 `qa_report.json`，修复并重跑后再部署。

## 第三步：部署与分阶段发布策略

| 阶段 | 内容范围 | 操作 |
| --- | --- | --- |
| **Day-0（开服即发）** | 官中基础包全量体检 + 锁定词纠偏（如 `Insight → 洞察`）+ 旧公测高置信度复用/纯英文回退 | 官中伴侣模式：`deploy_to_game.ps1 -TargetGameDir "<Open Beta 目录>" -PatchJson .\kb\patches\open_beta\output\runtime_patch_delta.json`（纯英文客户端则用默认 `runtime_patch.json`） |
| **Phase 1（硬错纠偏 + 补漏）** | 修复 `official_cn_audit_report.json` 中的结构/术语硬错、`official_stale_after_en_change`（英文已改官中未同步）与漏翻/残留英文 | 写入 `overrides/overrides.jsonl` -> 重合并校验 -> 按 `F9` 热重载 |
| **Phase 2（核心 UI 与机制精校）** | 结合 `official_zh_cn` 精校 `work/batches/batch_*_P1_*`（菜单/UI/职业/词缀）与 `P2_*`（装备/符文/恩赐），并复核 `official_diff_from_old_beta.tsv` | 同上 |
| **Phase 3（剧情文献精校与巡检）** | 精校 `P3_*`（剧情/NPC/任务）与 `P4_*`（文献/其他），收尾 `review_notebook.md` 与 `untranslated_runtime.log` 漏词 | 同上 |
| **后续热修** | Open Beta 任意小更新 | 直接重跑第二步脚本，过期热修会被自动拦截进 `stale_rejected.json` |
