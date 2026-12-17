# 《恶意不息》汉化知识库 Schema 与目录说明

> **命名约定**：`old_beta` 代表 **旧公测** 客户端；`open_beta` 代表 **Open Beta** 独立客户端。

## 目录结构

```text
nrfw_zh/
├── tools/
│   ├── src/                              # 7 个 C# (.NET 4.8) 工具源码
│   ├── bin/                              # 编译后的 EXE 与依赖 DLL
│   ├── build_tools.ps1                   # 一键编译全部 7 个工具
│   └── run_open_beta_pipeline.ps1        # Open Beta 发布后一键提取 + 匹配 + 分批 + 生成补丁
├── mod/
│   ├── src/NRFWChinesePatch.cs           # MelonLoader v0.7.3 运行时汉化 + 字体兜底 + 漏词捕获 Mod
│   ├── dist/NRFWChinesePatch.dll         # 编译好的 Mod DLL（不强绑定游戏名）
│   ├── build_mod.ps1                     # 重新编译 Mod
│   └── deploy_to_game.ps1                # 一键部署 Mod + runtime_patch.json + 字体到 Open Beta 目录
└── kb/
    ├── schema/                           # 本结构说明文档
    ├── old_beta/                         # 旧公测全量双语文本与字体备份
    │   ├── manifest.json                 # 提取清单（版本、时间、各 Bundle 数量）
    │   ├── localized_messages_raw.jsonl  # 原始提取行（含 Bundle / PathID 来源）
    │   ├── localized_messages.jsonl      # 去重后的规范化主库（按 id 主键）
    │   ├── bilingual_en_zh.tsv           # 一一对应的英汉对照总表（Excel 可直接打开）
    │   ├── localized_text_assets.json    # 长文档资源（privacyPolicy、termsOfService）
    │   ├── string_resources_legacy.jsonl # 遗留 StringResourcesAsset 英文表（审计用）
    │   ├── extra_text_audit.jsonl        # 无 TextMessage 绑定的 SubtitleAnimator 审计
    │   ├── conflicts_and_gaps.json       # 重复 ID 冲突与旧公测未翻译条目报告
    │   └── fonts/                        # 官方简中字体备份（NotoSerifSC-Regular/Bold.otf）
    ├── tm/                               # 翻译记忆库（Translation Memory）索引
    │   ├── tm_by_id.json                 # Id -> 双语文本与占位符元数据
    │   ├── tm_by_en_exact.json           # 英文原文精确匹配 -> 历史译文列表
    │   └── tm_by_en_norm.json            # 归一化英文索引
    ├── glossary/                         # 《恶意不息》官方专有词汇表与翻译规范
    │   ├── glossary.json                 # 机器可读词汇表（用于自动附词与 QA 校验）
    │   ├── glossary.tsv                  # Excel 可读词汇表
    │   ├── glossary.md                   # 人工查阅词汇表
    │   ├── glossary_candidates.tsv       # 从旧公测语料自动挖掘的候选词表
    │   └── style_guide.md                # 译文风格与格式规范
    └── patches/
        └── open_beta/                    # Open Beta 专用工作区
            ├── extracted/                # Open Beta 提取出的原始英文
            ├── overrides/                # Open Beta 人工定稿/热修持久化译文 (overrides.jsonl)
            ├── work/                     # DiffAndMatch 输出（auto_matched / to_translate / batches/）
            └── output/                   # 最终 merged_patch.jsonl、runtime_patch.json 与 qa_report.json
```

## 核心数据格式

### 1. `localized_messages_raw.jsonl`（原始提取行）
每行一条 JSON：`bundle`、`serialized_file`、`path_id`、`asset_name`、`id`、`en`、`zh_cn`、`zh_tw`。

### 2. `localized_messages.jsonl`（旧公测规范化主库）
按 `id` 去重合并（若 `id` 为空则以 `__noid__:<asset_name>:<en_hash8>` 为键）：
- `id`、`asset_name`、`category`（取 `id` 前两段）
- `en`、`zh_cn`、`zh_tw`、`en_norm`、`en_hash`、`placeholders`
- `status`: `translated` | `untranslated_in_baseline` | `empty`
- `sources`: 保留出现过的所有 `{bundle, serialized_file, path_id, asset_name}`

### 3. `to_translate.jsonl` 与 `work/batches/batch_XXX_*.json`
`DiffAndMatch.exe` 按六级优先级分类：
1. `PREV_OPEN_BETA_OVERRIDE`：命中上一轮 Open Beta `overrides.jsonl`（热修不重译，直接复用）
2. `EXACT_ID_AND_EN`：与旧公测 ID 和英文完全一致（直接复用）
3. `NEW_ID_EXACT_EN`：ID 变化但英文在 TM 中唯一命中（直接复用；多义则标 `needs_disambiguation`）
4. `ID_MATCH_EN_CHANGED`：ID 相同但英文改写（附 `old_en` + `old_zh_cn`）
5. `FUZZY_EN_MATCH`：归一化或相似度 >= 0.65（附 Top-3 历史参考句）
6. `BRAND_NEW`：全新文本（附命中的 `matched_glossary` 与 `placeholders`）

`ExportBatches.exe` 会进一步将 `to_translate.jsonl` 按 `category` 和 `id` 顺序分批打包，每批附带旧公测同任务的 `context_neighbors` 与 `glossary_in_batch`。

### 4. `runtime_patch.json`（Mod 运行时消费格式）
`MergePatch.exe` 按 **`overrides` > `translated` > `auto_matched`** 合并生成：
- `by_id`: `{ "<id>": "<zh_cn>" }`（优先精确拦截，杜绝多义短词误译）
- `by_en`: `{ "<en>": "<zh_cn>" }`（仅收录无歧义英文映射作为兜底）
- `text_assets`: `{ "<asset_name>": "<zh_cn>" }`（长文本资产）
