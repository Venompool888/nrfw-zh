# 《恶意不息》Open Beta 翻译风格与技术规范

本规范基于 **旧公测** 官方简体中文语料（`kb/old_beta/localized_messages.jsonl`，共 11,198 条已汉化文本）提炼，确保 Open Beta 新增文本与原有官中浑然一体。

## 1. 核心词汇原则（严禁另起炉灶）
- **Cerim** -> **塞利姆**（注意不是“赛利姆”）。
- **Pestilence** -> **灾疠**（注意不是“灾利”）；**Plague** -> **瘟疫**（形容词/装备品质作“染疫”）。两者在官方中译中**严格区分**，不可混用。
- **Quiet One(s)** -> **无声者**；**Unspoken** -> **不言者**；**Sayer** -> **出言者**。
- **Sacrament** -> **圣城**；**Isola Sacra** -> **圣地岛**；**Cerim Crucible** -> **塞利姆试炼**。
- **Whisper** -> **低语**；**Realm** -> **国度**；**Masterwork** -> **匠器**。
- **Insight** 固定译为 **洞察**。独立标签（包括 `ui.common.insight`）由词典直接填入。句中保留完整语义和格式，如 `Gain {0} Insight` 译为“获得{0}点洞察”。普通复数 `insights` 按语境翻译。
- **Traits** 译为 **特质**，**Classes** 译为 **职业**。职业预埋草案见 [open_beta_class_draft.md](open_beta_class_draft.md)。
- 其余官方词条与武器/护甲/关键词全集已录入 `glossary.json` / `glossary.tsv` / `glossary.md`，翻译前先查表，合并前由 `ValidatePatch.exe` 自动校验。

## 2. 性别代词与系统标签（必须原样保留）
官方简体中文存在两种特殊标记，翻译时**绝对不可删改或译坏**：
1. **玩家性别分支标签 `<%g 男性文本 | 女性文本 %>`**：
   - 示例：`<%g 你 | 妳 %>`、`<%g 你们 | 妳们 %>`。
   - Mod 直接拦截 `GetLocalizedRawText`，保留该标签即可触发游戏原生性别解析。
2. **自定义样式与图标标签**：
   - 富文本标签：`<color=#F2E6BD>...</color>`、`<b>...</b>`、`<i>...</i>`、`<style=...>...</style>`
   - 自定义状态/动作宏：`[!sPlague]...[/s]`、`[StatBleed]`、`[IconEquipLoad]`、`[action_dodge]`
   - 变量占位符：`{0}`、`{1}`、`{0:0.0}%`
   - **要求**：标签名、顺序、数量必须与英文原文完全一致（译文文字写在闭合标签内部）。

## 3. 标点与语气
- 中文标点使用全角中文标点（`，。！？；：“”`），省略号统一用 `...` 或 `……`（官中对话多用 `...`）。
- 物品描述、神殿/试炼台词保持冷峻克制的暗黑奇幻书面语；底层士兵、乞丐、酒馆 NPC 对话保持口语化与市井感。
- 装备词条与 UI 按钮力求简练，避免超长导致 UI 换行溢出（`ValidatePatch.exe` 会在译文长度显著超出英文时发出提醒）。

## 4. 如何扩充词汇表
当 Open Beta 出现新地名、新 NPC、新机制或新派系时：
1. 将新词条追加到 `kb/glossary/glossary.json`（专有名词 `strict: true`，多义普通词 `strict: false`）。
2. 只有在独立标签跨界面同译时才加 `"lock_exact": true`。它只匹配完整的 `en` 主词，忽略大小写和首尾空白，优先于旧公测同 ID 和同英文译文。句中术语及变体仍由 `strict` 校验。
3. 运行 `tools/sync_glossary.ps1` 同步更新 `glossary.tsv` 与 `glossary.md`。重新匹配、合并并校验后，修改才会进入补丁。
