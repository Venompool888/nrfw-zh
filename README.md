# 《恶意不息》(No Rest for the Wicked) 汉化知识库与 Open Beta 补丁流水线

本项目用于在 **旧公测** 版本中全量提取《恶意不息》游戏文本并构建中英双语知识库、专有词汇表与字体备份，以便在 **12 月 18 日 03:00（布里斯班时间）独立客户端的 Open Beta** 上线后，第一时间支持 **官方基础汉化包体检、硬错纠偏、漏翻补齐与系统精校**（并完整保留纯英文客户端的高置信度原台词复用与自动回退能力；确认情报与策略调整记录见 [intel_log.md](kb/patches/open_beta/intel_log.md)）。

> **版本名称严格区分**
> - **旧公测 (`kb/old_beta`)**：当前已安装的老测试/抢先体验客户端（`D:\SteamLibrary\steamapps\common\NoRestForTheWicked`），所有读取严格只读。
> - **Open Beta (`kb/patches/open_beta`)**：18 号上线的新独立测试客户端，两者在 Steam 中并存。

## v0.3.6 简繁双语独立汉化补丁（免 MelonLoader / 零依赖 · 默认启用无热键冲突 · 原生共存 MelonLoader 0.7.x · 支持 Steam Deck / Proton）

| 下载内容 | GitHub Releases | 夸克网盘（永久免提取码） | 百度网盘（永久链接） |
| --- | --- | --- | --- |
| **简繁双语汉化补丁** | [最新版本](https://github.com/Venompool888/nrfw-zh/releases/latest) | [夸克网盘](https://pan.quark.cn/s/41f4b68413eb) | [百度网盘](https://pan.baidu.com/s/1saW6_cbAy3s7u5jBrmXj7w?pwd=d2zg)（提取码 `d2zg`） |
| [外部修改器与安卓伴侣](https://github.com/Venompool888/nrfw-openbeta-trainer)（可选） | [最新版本](https://github.com/Venompool888/nrfw-openbeta-trainer/releases/latest) | [夸克网盘](https://pan.quark.cn/s/f2975fac53da) | [百度网盘](https://pan.baidu.com/s/1Lumh8FP1W9fK_2gofd68bA?pwd=3068)（提取码 `3068`） |

本包面向 Steam Open Beta 职业公测 **BuildID `37081` / SvnRevision `185812`**。原生 `version.dll` 根据游戏语言选择简中或繁中词表，无需额外运行库，也可与使用 `winmm.dll` 的 MelonLoader 0.7.x 共存。

- **`v0.3.6` 取消 `F8`/`F9` 热键占用 · 默认自动启用**：彻底移除 `F8` 开关、`F9` 热重载与 `UnityWndClass` `GWLP_WNDPROC` 窗口子类化，避免与游戏按键或其他 Mod 冲突；装好进入游戏即默认自动启用，切换「简体中文 ↔ 繁體中文 ↔ 英文」实时生效或自动还原。同步更新 4K 一图流、竖版 PDF、夸克安装/升级说明书、`使用说明.txt` 与 Steam Deck 指引。
- **`v0.3.5` 全量中英严格对照精修（保留，198 处）**：对 BuildID `37081` 全部 **15,640** 条有效英文条目（含官中直出与覆盖补丁）进行逐条复核，修复 **188** 条审计缺陷并同步 **10** 条跨模块联动条目（9 处 P0 次数/边界/机制修复、62 处 P1 过期旧稿/错译、117 处 P2 术语与格式统一；简中 62 处、繁中 165 处）。
- **特质 Quantum DB 二进制实效核验**：全部 **820** 条职业特质已与 `quantumDatabase.bin` 完成核对，简繁数字与 `{0}` 占位符 **0 偏差**；384 个当前生效特质中 382 个与原生英文吻合，仅 2 处官方上游极小/上限出入（`bloodRite` 5.75s vs 6s、`graveDebt` 32.04% 且上限 255 层），补丁保持忠实于官方英文。
- **简繁覆盖**包括简中 **4,404** 条、繁中 **6,213** 条差量消息，另有每种语言各 2 份长文本和 65 条界面规则。简繁校对表分别有 **4,552** 和 **5,318** 条。
- **隐藏物品**当前共覆盖 **1,072** 条隐藏文本（937 条官译回填 + 135 条人工校订，本版修正 2 处繁中译名）。
- **原生代理 (`v0.3.6-standalone`)**：
  - **主菜单版本号角标直显**：自动读取 `StreamingAssets/build_version.json` 的 `BuildID` 与 `runtime_patch_delta.json` 的 `patch_version`，进入主菜单后在版本号旁显示 `|  汉化优化 v0.3.6`（繁体：`漢化優化 v0.3.6`），切语言时同步切换或还原。
  - **零热键占用 · 默认自动启用**：已移除 `GWLP_WNDPROC` 窗口子类化与 `F8`/`F9` 热键钩子，不占用任何游戏按键；继续保留无锁双语不可变扁平表、`il2cpp_gchandle_new` 强引用缓存及 `HiddenMsgFieldGuard` RAII 隐藏条目放行守卫。
  - **原生共存 MelonLoader 0.7.x（`winmm.dll`）**：无 MelonLoader 时走 `UnityPlayer.dll` `GetProcAddress("il2cpp_init")` IAT 快速通道；检测到 MelonLoader 0.7.x（`winmm.dll`）覆盖 `GetProcAddress` IAT 时，自动通过 `UnityPlayer.dll` 主线程消息泵（`PeekMessageW`/`PeekMessageA`/`GetMessageW` IAT）回退 + 后台共存看门狗在 Unity 主线程安全初始化全部 MinHook 并刷新已有 UI 绑定，全流程单包统一、零切换。
  - **未捕获崩溃归因与自检诊断**：新增 `UnhandledCrashLogger`（`SetUnhandledExceptionFilter`）与 `ActiveHookScope`，无缓冲输出 `[FATAL]` 故障模块、RVA 与最近命中钩子；部署与启动时自动识别 MelonLoader 0.7.x（`winmm.dll`）共存环境，同时拦截旧版无 `winmm.dll` 的 MelonLoader 与残留 `Mods/NRFWChinesePatch.dll` 冲突并输出中文状态摘要（`【汉化补丁状态：正常生效】`）。
  - **第三方 DLL 链式共存 (`version_chain.dll`)**：`JsonLoaderThread`（避开 `DllMain` 加载锁）支持自动加载同目录下的 `version_chain.dll`，方便与其他基于 `version.dll` 的 Mod/加载器共存。
- **与 MelonLoader / 玩法 Mod 共存（同一补丁包，无需卸载或替换）**：
  - **只用汉化**：照旧把 `version.dll` + `runtime_patch_delta.json` 放进游戏根目录，免 MelonLoader、零依赖。
  - **汉化 + Mod 同开**：直接安装 **MelonLoader 0.7.x（默认使用 `winmm.dll`）** 并把玩法 Mod 放进 `Mods/`，**无需卸载或替换汉化补丁**，二者自动共存。
  - **注意**：切勿使用旧版（0.6.x）或手动改名为 `version.dll` 的 MelonLoader（会直接覆盖汉化补丁），也不要在 `Mods/` 中残留旧版 `NRFWChinesePatch.dll`（避免重复打补丁）。
- **开箱即用防踩坑包内指引（纯 2 文件零脚本流程）**：
  - **1 秒安装（Windows）**：将 `NRFW_OpenBeta_ZH_v0.3.6_Standalone.zip` 解压出的 **`version.dll`** 与 **`runtime_patch_delta.json`** 复制到 Open Beta 游戏根目录（`NoRestForTheWicked.exe` 同级目录，**切勿放进 `NoRestForTheWicked_Data` 子目录**）。包内同步附带 `[极度易错必看]不要放进这个 NoRestForTheWicked_Data 目录里面.png` 与 `示例图.png` 对照防错。**本版 `v0.3.6` 更新了 `version.dll`，从 `v0.3.5` 及更早版本升级须先退出游戏并同时覆盖 `version.dll` 与 `runtime_patch_delta.json` 两个文件**。
- **Steam Deck / Linux (Proton)**：桌面模式下将上述两文件复制到 Open Beta 游戏根目录，直接打开包内 **`SteamDeck启动选项_点开复制.txt`** 复制第一行填入 Steam **属性 -> 通用 -> 启动选项**：`WINEDLLOVERRIDES="version=n,b" %command%`。
- **默认自动启用与切语言实时联动**：
  - **默认自动启用（已取消 `F8` / `F9` 热键占位）**：自 `v0.3.6` 起不再绑定 `F8` / `F9` 快捷键，避免与游戏按键或其他 Mod 冲突；装好后选择简体中文或繁体中文即自动生效，更新补丁时退出游戏覆盖文件重启即可。
  - **简 / 繁 / 英切语言实时联动**：在设置中切换「简体中文 ↔ 繁体中文 ↔ 其他语言」时，已拦截的硬编码 UI、游戏文本与主菜单角标即时切换或自动恢复原文。
- **1 秒卸载 / 清理旧版 MelonLoader**：退出游戏后删除游戏根目录下的 `version.dll`、`runtime_patch_delta.json`（及运行生成的 `nrfw_zh_patch.log`）即可完全恢复原版（Steam Deck 请同步清空启动选项）；若不再使用旧版 MelonLoader，请先备份其他 Mod 和配置，再按需清理根目录下的 `MelonLoader/`、`Mods/`、`Plugins/`、`UserLibs/`、`UserData/`、`dobby.dll` 与旧 `version.dll` 即可（绝不触碰 `AppData` 存档）。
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
