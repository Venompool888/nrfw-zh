# 《恶意不息》(No Rest for the Wicked) 汉化知识库与 Open Beta 补丁流水线

本项目用于在 **旧公测** 版本中全量提取《恶意不息》游戏文本并构建中英双语知识库、专有词汇表与字体备份，以便在 **12 月 18 日 03:00（布里斯班时间）独立客户端的 Open Beta** 上线后，第一时间支持 **官方基础汉化包体检、硬错纠偏、漏翻补齐与系统精校**（并完整保留纯英文客户端的高置信度原台词复用与自动回退能力；确认情报与策略调整记录见 [intel_log.md](kb/patches/open_beta/intel_log.md)）。

> **版本名称严格区分**
> - **旧公测 (`kb/old_beta`)**：当前已安装的老测试/抢先体验客户端（`D:\SteamLibrary\steamapps\common\NoRestForTheWicked`），所有读取严格只读。
> - **Open Beta (`kb/patches/open_beta`)**：18 号上线的新独立测试客户端，两者在 Steam 中并存。

## v0.3.3 简繁双语独立汉化补丁（免 MelonLoader / 零依赖 · 支持 Steam Deck / Proton）

| 下载内容 | GitHub Releases | 夸克网盘（永久免提取码） | 百度网盘（永久链接） |
| --- | --- | --- | --- |
| **简繁双语汉化补丁** | [最新版本](https://github.com/Venompool888/nrfw-zh/releases/latest) | [夸克网盘](https://pan.quark.cn/s/41f4b68413eb) | [百度网盘](https://pan.baidu.com/s/1saW6_cbAy3s7u5jBrmXj7w?pwd=d2zg)（提取码 `d2zg`） |
| [外部修改器与安卓伴侣](https://github.com/Venompool888/nrfw-openbeta-trainer)（可选） | [最新版本](https://github.com/Venompool888/nrfw-openbeta-trainer/releases/latest) | [夸克网盘](https://pan.quark.cn/s/f2975fac53da) | [百度网盘](https://pan.baidu.com/s/1Lumh8FP1W9fK_2gofd68bA?pwd=3068)（提取码 `3068`） |

面向普通玩家提供纯原生 `version.dll` 代理方案，**无需安装 MelonLoader、不联网下载任何运行库**，同一套 `version.dll` + `runtime_patch_delta.json` 自动适配游戏内**简体中文**与**繁体中文**（已适配 Steam **Open Beta 职业公测 Hotfix 1 · 游戏内 BuildID `36823` / Steam `experimental` BuildID `27503322`**，并兼容 BuildID `36789+`）：

- **覆盖范围（一包双语自动适配 · 全库可译英文清零）**：
  - **简体中文 (`zh_cn`)**：收录针对 Open Beta Hotfix 1 的 **`4,358` 条精选 `LocalizedMessage` 纠错、补全与全量 TMP 视觉高亮优化**（基于 `overrides.jsonl` `4,524` 条精校语料 + **`1,066` 条隐藏/脱敏条目全覆盖**：`949` 条官译精准回填 [`371` 物品名 + `372` 物品描述含 `24` 件高阶隐藏工具 + `206` 条唯一高置信度隐藏剧情/过场/竞技场/宝典/任务条目] + `117` 条纯英文隐藏条目精译，全库 `15,628` 条有英文原文条目缺漏为 `0`，可译隐藏条目 `remTranslatable = 0`；同时补齐开发占位 NPC 简中名并恢复埃莉诺告别台词性别标签）、**`2` 项长文本资源 (`LocalizedTextAsset`)**，以及 **`65` 处官方 UI 预制体漏绑多语言组件的硬编码英文修复**（`50` 条通用文本 + `15` 条控件名精确限定规则）。
  - **繁体中文 (`zh_tw`)**：收录 **`5,823` 条臺灣繁體中文精校與補全 `LocalizedMessage`**（基於 `overrides_zh_tw.jsonl` `4,942` 條精校語料 + **`1,066` 條隱藏/脫敏條目全覆蓋**：`949` 條官譯精準回填 + `117` 條純英文隱藏條目精譯，涵蓋全庫審校與劇情上下文深校、繁中陳舊職業/特性與簡體字殘留清理、Hotfix 1 同步、原版繁中漏翻補齊及 TMP 語義視覺高亮移植）、**`2` 项 `LocalizedTextAsset`**，以及 **`65` 处對應繁中硬編碼 UI**（`50` 條通用文本 + `15` 條控件名精確限定規則）。
- **无锁底层架构与隐藏装备放行 (`v0.3.2-standalone` · `v0.3.3` 原样复用)**：采用双语无锁不可变扁平表 (`PatchSnapshot` 含 `zhCn`/`zhTw` 双 `LocaleSnapshot` + 联合 UI 快筛位图) 与 `il2cpp_gchandle_new` 强引用 `Il2CppString*` 槽位缓存，热路径零 `VirtualQuery`、零 `SRWLOCK`、零重复 GC 分配、零主线程 `FlushFileBuffers`；**`FromLocalizedMessage` / `NodeToCommands_Translation` / `ResolveText` 三处条件放行钩子仅在 `msg.Id` 命中 `by_id` 时绕过 `HiddenInThisBuild` 空串早退，确保 `1,066` 条隐藏条目译文在游戏内正常显示**；主线程 `il2cpp_init[_utf16]` 同步初始化消除启动崩溃，保留无锁 `KernelBase` 转发与 `StreamingAssets/build_version.json` 优先探测。
- **1 秒安装（Windows）**：将 `NRFW_OpenBeta_ZH_v0.3.3_Standalone.zip` 解压出的 **`version.dll`** 与 **`runtime_patch_delta.json`** 复制到游戏根目录（`NoRestForTheWicked.exe` 同级目录），游戏内语言选择**简体中文**或**繁体中文**均可自动生效（✅ **`v0.3.2` 玩家只需覆盖 `runtime_patch_delta.json` 单文件即可热更新**；⚠️ **`v0.3.1` 及更早版本升级必须同时覆盖 `version.dll` 与 `runtime_patch_delta.json` 两个文件**，以启用隐藏装备底层放行钩子）。
- **Steam Deck / Linux (Proton)**：同样将上述两文件复制到 Open Beta 游戏根目录，并在 Steam **属性 -> 通用 -> 启动选项** 中填入 `WINEDLLOVERRIDES="version=n,b" %command%`（适用于 Open Beta BuildID `36789+` / Hotfix 1 BuildID `36823`）。
- **游戏内快捷键与切语言联动**：
  - **`F8`**：在简体中文或繁体中文模式下均可实时切换「官方原版译文 / 优化汉化补丁」并立即刷新界面（含硬编码 UI 双向同步切换）。
  - **`F9`**：热重载修改后的 `runtime_patch_delta.json` 并立即刷新界面。
  - **简 / 繁 / 英切语言实时联动**：在设置中切换「简体中文 ↔ 繁体中文 ↔ 其他语言」时，已拦截的硬编码 UI 与游戏文本即时切换或自动恢复原文。
- **1 秒卸载**：退出游戏后删除游戏根目录下的 `version.dll`、`runtime_patch_delta.json`（及运行生成的 `nrfw_zh_patch.log`）即可完全恢复原版（Steam Deck 请同步清空启动选项）。
- **开发者本地编译与部署**：需先克隆 [MinHook](https://github.com/TsudaKageyu/minhook) 至 `mod/native_proxy/third_party/minhook`，随后运行：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\mod\native_proxy\build_proxy.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File .\mod\deploy_standalone.ps1 -TargetGameDir "<游戏根目录>"
```

## 旧公测全量提取成果

[ExtractLocalization.cs](tools/src/ExtractLocalization.cs) 已扫描 `resources.assets`、`globalgamemanagers.assets` 与 `StreamingAssets/aa/StandaloneWindows64/*.bundle` 全量 11 个 AssetBundle（含 19.6 GB、4,154 个场景文件的 `world_scenes_all`）：

- **主文本 (`LocalizedMessage`)**：原始提取 **12,279** 条，按 `id` 去重后 **11,763** 条规范条目
  - 已汉化（英汉一一对应）：**11,198** 条
  - 旧公测中暂未翻译（预埋/未实装任务等）：**562** 条
  - 空原文占位：**3** 条；重复 ID 冲突：**0** 条
- **长文本资产 (`LocalizedTextAsset`)**：**2** 份（`privacyPolicy`、`termsOfService`，含英/简中/繁中）
- **遗留英文表 (`StringResourcesAsset`)**：**6,630** 条（存为 `kb/old_beta/string_resources_legacy.jsonl` 作审计参考）
- **无绑定字幕审计 (`SubtitleAnimator`)**：**156** 条（均已核实为编辑器占位符 `<color=red>No LocalizedMessage set!</color>`，无漏网台词）
- **官方中文字体备份 (`kb/old_beta/fonts/`)**：已提取 `NotoSerifSC-Regular.otf`（10.23 MB）与 `NotoSerifSC-Bold.otf`（10.35 MB）
- **核心词汇表 (`kb/glossary/glossary.json` v1.3)** 收录 **200** 条旧公测及 Open Beta 核验术语（含 38 条已实装 Open Beta 职业、势力与系统机制词条）。专有名词 **Insight → 洞察** 已锁定，新旧键的独立标签均优先采用词典译名。

## 目录速查

- **旧公测双语对照总表（Excel 直开）**：`kb/old_beta/bilingual_en_zh.tsv`
- **旧公测规范化主库（JSONL）**：`kb/old_beta/localized_messages.jsonl`
- **旧公测官方简中字体备份**：`kb/old_beta/fonts/NotoSerifSC-Regular.otf`、`NotoSerifSC-Bold.otf`
- **翻译记忆索引（TM）**：`kb/tm/tm_by_id.json`、`kb/tm/tm_by_en_exact.json`、`kb/tm/tm_by_en_norm.json`
- **《恶意不息》专有词汇表与风格规范**：`kb/glossary/glossary.json` / `glossary.tsv` / `glossary.md`、`kb/glossary/style_guide.md`
- **本地化审校与工程避坑经验**：[kb/LOCALIZATION_LESSONS.md](kb/LOCALIZATION_LESSONS.md)
- **知识库 Schema 说明**：`kb/schema/kb_schema.md`
- **Open Beta 情报与策略调整日志**：`kb/patches/open_beta/intel_log.md`
- **Open Beta 作业目录与分阶段发布指南**：`kb/patches/open_beta/README.md`
- **MelonLoader 运行时汉化 Mod**：`mod/src/NRFWChinesePatch.cs` -> `mod/dist/NRFWChinesePatch.dll`（v1.1.0）

## Open Beta 上线后一键流程

1. **客户端预检**。检查文本结构、字体与 Mod 方法签名。若显示 `INCOMPLETE`，按提示完成首启后复查或查看全量提取清单。

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\check_open_beta_compat.ps1 -GameDir "<Open Beta 客户端目录>"
```

2. **全量提取（兼容纯英文裁剪字段 + `--min-count 1000` 熔断）+ 匹配 + 优先级分批 + Day-0 补丁**：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\run_open_beta_pipeline.ps1 -OpenBetaDir "<Open Beta 客户端目录>"
```

3. **部署第一版（Day-0）补丁到 Open Beta 客户端**：

```powershell
# 纯英文客户端或全量覆盖（runtime_patch.json）：
powershell -NoProfile -ExecutionPolicy Bypass -File .\mod\deploy_to_game.ps1 -TargetGameDir "<Open Beta 客户端目录>"
# 若 Open Beta 自带官方基础汉化包，可仅部署最小纠错/补漏/精校伴侣补丁（runtime_patch_delta.json）：
powershell -NoProfile -ExecutionPolicy Bypass -File .\mod\deploy_to_game.ps1 -TargetGameDir "<Open Beta 客户端目录>" -PatchJson .\kb\patches\open_beta\output\runtime_patch_delta.json
```

4. **分阶段纠错、补漏、精校与热修（Hotfix）维护**：
   - **Phase 1（硬错纠偏 + 漏翻补齐）**：开服自动体检产出 `output/official_cn_audit_report.json` 与 `work/official_diff_from_old_beta.tsv`，优先修复官中占位符/宏/标签损坏、锁定术语错译、`official_stale_after_en_change`（英文已改但官中未同步）与漏翻/残留英文；
   - **Phase 2（核心界面与机制精校）**：结合批次中的 `official_zh_cn` 优先精校 `work/batches/` 中 `P1_UI_SYSTEM`（菜单/设置/职业/词缀）与 `P2_GEAR_SKILLS`（装备/符文/恩赐）；
   - **Phase 3（剧情文献精校与巡检）**：补齐/精校 `P3_QUEST_DIALOG`（剧情/NPC/任务）与 `P4_LORE_OTHER`（文献/其他）；
   - **拿不准小本本**：多义词、短词、`needsReview.*` 键、英文已改官中未同步（`official_stale_en_changed`）、官中与旧译分歧（`official_diverged_from_tm`）、AI 标 `"uncertain": true` 条目及运行时漏词会由 `UpdateNotebook.exe` 自动汇总至 `kb/patches/open_beta/review_notebook.md`（附推断实机位置与排查建议）；
   - 所有人工定稿写入 `kb/patches/open_beta/overrides/overrides.jsonl`（合并时强制校验 `id + en` 完全一致，任何过期热修条目自动拦截至 `stale_rejected.json`，绝不误复用）；
   - 游戏内按 **`F9`** 热重载 `runtime_patch.json`，按 **`F10`** 开关漏词捕获器 `untranslated_runtime.log`。

## 开发编译与回归测试

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\build_tools.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File .\mod\build_mod.ps1 -GameDir "D:\SteamLibrary\steamapps\common\NoRestForTheWicked"
powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\run_self_tests.ps1
```
