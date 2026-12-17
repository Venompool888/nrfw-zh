# 《恶意不息》汉化知识库 Schema 与目录说明

> **命名约定**：`old_beta` 代表 **旧公测** 客户端；`open_beta` 代表 **Open Beta** 独立客户端。

## 目录结构

```text
nrfw_zh/
├── tools/
│   ├── src/                              # 7 个 C# (.NET 4.8) 工具源码
│   ├── bin/                              # 编译后的 EXE 与依赖 DLL
│   ├── build_tools.ps1                   # 一键编译全部 8 个工具
│   ├── check_open_beta_compat.ps1        # Open Beta 客户端预检脚本（Schema/字体/Hook）
│   ├── run_open_beta_pipeline.ps1        # Open Beta 一键提取 + 匹配 + 分批 + 生成补丁
│   └── run_self_tests.ps1                # 自动化回归测试套件
├── mod/
│   ├── src/NRFWChinesePatch.cs           # MelonLoader v0.7.3 运行时汉化 Mod (v1.1.0)
│   ├── dist/NRFWChinesePatch.dll         # 编译好的 Mod DLL（不强绑定游戏名）
│   ├── build_mod.ps1                     # 重新编译 Mod
│   └── deploy_to_game.ps1                # 一键部署 Mod + runtime_patch.json + 字体到 Open Beta 目录
└── kb/
    ├── schema/                           # 本结构说明文档
    ├── old_beta/                         # 旧公测全量双语文本与字体备份
    │   ├── manifest.json                 # 提取清单（含 detected_mode、版本、各 Bundle 数量）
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
    │   ├── glossary.json                 # 机器可读词汇表（锁定独立标签、批次附词、QA 校验）
    │   ├── glossary.tsv                  # Excel 可读词汇表
    │   ├── glossary.md                   # 人工查阅词汇表
    │   ├── glossary_candidates.tsv       # 从旧公测语料自动挖掘的候选词表
    │   └── style_guide.md                # 译文风格与格式规范
    └── patches/
        └── open_beta/                    # Open Beta 专用工作区
            ├── intel_log.md              # 情报核实与策略调整日志（官中基础包体检+精校）
            ├── extracted/                # Open Beta 提取出的原始英文（与官中基础包 zh_cn）
            ├── overrides/                # Open Beta 人工定稿/纠错/精校持久化译文 (overrides.jsonl)
            ├── work/                     # DiffAndMatch 输出（auto_matched / to_translate / batches/ / official_cn_snapshot.jsonl / official_diff_from_old_beta.tsv）
            └── output/                   # merged_patch.jsonl、runtime_patch.json、runtime_patch_delta.json、official_cn_audit_report.json、stale_rejected.json、qa_report.json
```

## 核心数据格式

### 1. `runtime_patch.json`（Schema v2 — Mod 运行时消费格式）
`MergePatch.exe` 按 **`overrides` > `translated` > `auto_matched`** 合并生成，且当提供 `--target-raw` 时强制校验人工译文的 `id + en` 与当前版本完全一致（过期译文一律拒绝写入并记录于 `stale_rejected.json`）：
- `schema_version`: `2`
- `patch_mode`: `"full"`（全量补丁 `runtime_patch.json`）或 `"delta_only"`（最小差量伴侣补丁 `runtime_patch_delta.json`，仅收录与目标官中不一致的纠错/补漏/精校条目，`by_en` 为空，`untranslated_ids` 仅含官中缺失或仍为英文的条目）
- `by_id`: `{ "<id>": "<zh_cn>" }`（优先按 ID 精确拦截）
- `by_en`: `{ "<en>": "<zh_cn>" }`（仅收录全局无歧义英文映射，彻底剔除 `Free`/`Resolution`/`Leather` 等多义词；`delta_only` 模式下为空）
- `untranslated_ids`: `[ "<id>", ... ]`（当前版本存在但尚未翻译的 `Id` 列表；Mod 遇此列表或开启 `StrictIdMatching` 时严格保留英文并记录到 `untranslated_runtime.log`，绝不误走 `by_en`）
- `text_assets`: `{ "<asset_name>": "<zh_cn>" }`（仅当目标版本英文全文与旧公测完全一致时才复用旧版长文本译文）

> **官中基础包体检与精校字段**：当 Open Beta 存在官方 `zh_cn` 时，`to_translate.jsonl` / `to_translate.tsv` 与 `work/batches/*.json` 会附带 `official_zh_cn` 字段；`work/official_cn_snapshot.jsonl` 用于驱动 `output/official_cn_audit_report.json` 官中体检报告，`work/official_diff_from_old_beta.tsv` 记录英文未变但官中相对旧公测发生改动的条目。

### 2. `qa_report.json`（分级阻断式质检报告）
`ValidatePatch.exe` 区分 `legacy_baseline`（继承自旧公测的官中条目）与 `new_translation`（Open Beta 新增/人工/覆盖条目）：
- `new_translation_error_count` / `new_structural_error_count` / `new_glossary_error_count`：任何新增结构性错误（占位符次数缺失、`[action_dodge]`/`[!s...]` 宏、富文本嵌套错误、`<%g ... | ... %>` 语法）或严格词汇表违规均返回退出码 `2` 阻断发布；
- `legacy_baseline_error_count` / `legacy_issues`：旧公测官方原文自带的历史问题仅做记录，默认不阻断流水线（可通过 `--fail-on-legacy` 开启全量阻断）。当前词典锁定的独立标签始终按新译文检查。

### 3. 词典锁定
`glossary.json` 中的 `lock_exact` 默认为 `false`。启用后，整条原文匹配 `en` 主词时直接采用 `zh_cn`，匹配时忽略大小写和首尾空白。来源标记为 `GLOSSARY_EXACT`。人工定稿仍优先合并，若与锁定译名不一致，默认质检以 `locked_label_mismatch` 拦截。长句和英文变体继续按 `strict` 检查。
