# `overrides.jsonl` 说明（Open Beta 热修译文持久化）

本文件用于保存在 Open Beta 阶段已完成审校的人工译文（或覆盖官方词条的本地修改），每行一条 JSON：

```json
{"id":"...","en":"...","zh_cn":"..."}
```

每次 Open Beta 发布热修（Hotfix）后运行 `tools/run_open_beta_pipeline.ps1` 时：
1. `DiffAndMatch.exe` 会优先通过 `--prev-overrides` 读取本文件，将 `id` 与 `en` 均未变动的已译条目直接标为 `PREV_OPEN_BETA_OVERRIDE` 并自动复用；
2. `MergePatch.exe` 合并最终补丁时按 **`overrides` > `translated` > `auto_matched`** 的优先级覆盖生效。
