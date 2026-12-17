# Open Beta 职业系统预埋词汇与译名草案

从 **旧公测** 的 `kb/old_beta/localized_messages.jsonl` 中，我们已经挖掘出 **36 个职业相关条目（`classes.*`）** 及职业界面键（`needsReview.ui.*`）。其中仅 4 个有旧公测官方译文，其余 31 个实质职业（剔除 `None` 占位）为开发商提前预埋但尚未汉化的英文原型。

> **重要避坑提醒（`ui.common.insight`）**
> - 旧公测 `ui.common.insight`（Id=`ui.common.insight`）的官方译文是 **“详情”**！
> - 若 Open Beta 中把职业系统资源直接改为 `Insight`，或者沿用了旧键但显示在职业面板，**绝对不可自动沿用“详情”**，必须按 Open Beta 设定覆盖为 **“洞察”**（已写入 `glossary.json`）。

---

## 一、已确认词条（可直接锁定）

| 英文 (EN) | 规范简中 (ZH-CN) | 来源 | 说明 |
| --- | --- | --- | --- |
| Insight | **洞察** | Open Beta 已知设定 | 避开旧公测 `ui.common.insight` 的“详情” |
| Traits / Trait | **特质** | Open Beta 已知设定 | 对应预埋键 `needsReview.ui.classScreen.unlockTrait` |
| Classes / Class | **职业** | Open Beta 职业系统 | 对应预埋键 `needsReview.ui.menuSelector.classes` |
| Berserker | **狂战士** | 旧公测 `classes.berserkerName` | 巨斧横扫近战 |
| Brute | **蛮兵** | 旧公测 `classes.bruteName` | 单手棍棒格斗系 |
| Plaguebearer | **瘟疫使者** | 旧公测 `classes.plaguebearerName` | 瘟疫施法者 |
| Mystic | **神秘**（待审） | 旧公测 `classes.mysticName` | 旧公测曾译“神秘”，Open Beta 若为正式职业可酌情定为“秘术师” |

---

## 二、旧公测已预埋、待定稿的 31 个英文职业原型（供开服核对定名）

开服跑完 `DiffAndMatch.exe` 后，实装进 Open Beta 的职业会直接出现在 `P1_UI_SYSTEM` 批次中；以下草拟译名供你提前审定：

| ID 键 (`classes.*`) | 英文名 | 预埋英文定位摘要 | 建议简中译名（待定稿） |
| --- | --- | --- | --- |
| `classes.archerName` | Archer | 弓箭手原型（Mock 描述） | 弓箭手 |
| `classes.asceticName` | Ascetic | 双持双节棍的精神系武僧 | 苦行僧 |
| `classes.assassinName` | Assassin | 潜行、背刺、副手空置 | 刺客 |
| `classes.barbarianName` | Barbarian | 挥舞巨棒突破敌阵 | 野蛮人 |
| `classes.blademasterName` | Blademaster | 挥舞曲刃巨剑的虔诚剑士 | 剑圣 / 剑豪 |
| `classes.clericName` | Cleric | 辅助型神圣战士（治疗与惩戒） | 牧师 |
| `classes.contortionistName` | Contortionist | （Mock 描述） | 柔术师 / 诡行者 |
| `classes.crusaderName` | Crusader | 挥舞巨锤惩恶的神圣战士 | 十字军 |
| `classes.cutthroatName` | Cutthroat | 依赖速度与精准的敏捷剑客 | 割喉者 / 恶徒 |
| `classes.dragoonName` | Dragoon | 依托信仰跳跃突刺的长矛手 | 龙骑士 |
| `classes.exorcistName` | Exorcist | （Mock 描述） | 驱魔人 |
| `classes.fencerName` | Fencer | 灵巧迅捷刺击的决斗者 | 击剑手 / 决斗家 |
| `classes.flagellantName` | Flagellant | （Mock 描述） | 苦修者 / 鞭笞者 |
| `classes.frostMageName` | Frost Mage | 冰冻、寒冷、碎冰主题法师 | 冰霜法师 |
| `classes.guardianName` | Guardian | 力量敏捷兼修的直剑均衡战士 | 守护者 |
| `classes.harbingerName` | Harbinger | 挥舞镰刀结合死灵法术的先驱 | 先驱者 / 死兆使 |
| `classes.knightName` | Knight | 挥舞双手巨剑的坚毅勇士 | 骑士 |
| `classes.marauderName` | Marauder | 贴身换血高伤的斧系战士 | 劫掠者 |
| `classes.marksmanName` | Marksman | （Mock 描述） | 神射手 |
| `classes.monkName` | Monk | 结合体力与专注的精神武术家 | 武僧 |
| `classes.necromancerName` | Necromancer | （Mock 描述） | 死灵法师 |
| `classes.paladinName` | Paladin | 神圣战锤战士/守护者 | 圣骑士 |
| `classes.pilgrimName` | Pilgrim | （Mock 描述） | 朝圣者 |
| `classes.pyromancerName` | Pyromancer | 火焰、点燃、爆炸主题法师 | 烈焰法师 / 控火师 |
| `classes.rogueName` | Rogue | 高体力消耗的双持游击职业 | 潜行者 / 游荡者 |
| `classes.sentinelName` | Sentinel | 擅长长柄武器控场的哨卫 | 哨兵 / 哨卫 |
| `classes.stormBringerName` | Storm Bringer | 连锁闪电主题快节奏法师 | 唤雷师 / 风暴使 |
| `classes.templarName` | Templar | （Mock 描述） | 圣殿骑士 |
| `classes.tricksterName` | Trickster | （Mock 描述） | 欺诈师 / 诡术师 |
| `classes.viperName` | Viper | 以皮鞭中距离驱邪的圣洁驱魔人 | 毒蛇 / 灵鞭使 |
| `classes.warlordName` | Warlord | 挥舞双手武士刀配微弱奥术的武士 | 督军 / 战神 |
| `classes.witchName` | Witch | （Mock 描述） | 女巫 |
| `classes.wraithName` | Wraith | 使用忍术幻影与快斩的忍者 | 幽灵 / 忍影 |
