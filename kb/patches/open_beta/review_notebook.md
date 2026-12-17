# Open Beta 拿不准小本本（待核查与语境排查清单）

- 待核实 (`open`)：**2** 条 | 已敲定 (`resolved`)：**0** 条
- 用法：平时翻译或测试时遇到拿不准的词条统一记到这里；核实后将定稿写入 `overrides/overrides.jsonl`，并把 `review_notebook.jsonl` 中对应条目 `status` 改为 `resolved`。

## 待核实条目 (2)

### 很可能出现的位置：职业选择 / 职业特质界面

- [ ] **`classes.mysticName`** — EN: `Mystic`
  - **暂定译法**：神秘（待确认是否改为秘术师/神秘学者）
  - **拿不准原因**：`pre_open_beta_watch` — 旧公测 classes.mysticName 译作“神秘”（同时 keywords.facets.focusGainIncreased2.Name 亦作“神秘”），需看 Open Beta 职业说明定名。
  - **资源包定位**：qdb_assets_all(核心数据表)
  - **线索与候选**：旧公测 classes.mysticName => 神秘 | 旧公测 descriptions 为 Mocked description for Mystic.
  - **排查建议**：在 Open Beta 职业创建面板查看 Mystic 的具体描述与技能流派后再最终定名。

### 很可能出现的位置：通用 UI 按钮 / 弹窗标签（或被职业系统复用）

- [ ] **`ui.common.insight`** — EN: `Insight`
  - **暂定译法**：洞察（若仍在非职业详情弹窗则保留“详情”）
  - **拿不准原因**：`pre_open_beta_watch` — 旧公测 ui.common.insight 译作“详情”，但 Open Beta 职业系统 Insight 译为“洞察”，需确认该键实际归属界面。
  - **资源包定位**：qdb_assets_all / static_scenes_all
  - **线索与候选**：旧公测 ui.common.insight => 详情 | Open Beta 已知职业系统 Insight => 洞察
  - **排查建议**：开服后先打开职业与属性界面看是否显示“洞察”，再对照背包/物品弹窗是否仍用此键表示“详情”。

