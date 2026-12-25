# 《恶意不息》本地化审校与工程避坑经验总结 (LOCALIZATION_LESSONS.md)

本文沉淀 `nrfw-zh` 在 Open Beta 官中体检、全量译文审校（Phase 1 / Phase 2 / 全量 245+ 处缺陷修复）、隐藏脱敏物品回填、原生 `version.dll` 适配及构建打包中踩过的全部真实坑与可复用准则。

> **配套规范**：术语表与格式规范见 [style_guide.md](glossary/style_guide.md) / [glossary.md](glossary/glossary.md)；发版与分发规范见 [DISTRIBUTION.md](../DISTRIBUTION.md)。

---

## 一、剧情与对话审校铁律：按完整场景合并上下文，严禁孤立改单句

**核心教训**：单句审校极易出现两种翻车——① 误判说话人/世界观称呼而错改本就正确的译文；② 忽略前后句语法衔接，放过或制造断句割裂。

**强制流程**：
1. 审校任意剧情/NPC/任务台词前，**必须按场景前缀把全部相邻行合并通读**（同时对照 Open Beta 官中原生行、`overrides`、`old_beta` 基线）。
2. 逐项核对：说话人与受话人是谁 → 代词指向谁 → 跨句省略号/破折号是否语法连贯 → 同场景地名/物件/称呼是否统一。

**已验证典型案例**：

| 场景 / 键名 | 错误成因 | 实证与修正 |
| --- | --- | --- |
| `inquisitorsBlockingNamelessPass.retalkLine1` (`silent one`) | 仅凭单句小写 `silent one` 误判“审判者不会称主角为不言者”，擅自将简中官译 `不言者` 改为 `沉默之人` | 合并同任务线 `inquisitorsBlockingCerimChamber.thirdInteractLine6` 与 `inquisitorsJointInteract.interactLine1` 后，审判者明确直呼主角 `Unspoken`（不言者），且两版简中官译均作 `不言者`。已回退简中为 `不言者`（保留 `<%g 你 \| 妳 %>`）。 |
| `inquisitorsBlockingNamelessPass.interactLine1`–`2` | `cleanse A of B` 误读为「神弃之山口」，下句 `washed it down to purest stone` 脱节作「化为最为洁净之石」 | 合并为连贯句式：「我们已净除山口中为神所弃之徒...」→「...将此地冲刷得只剩最洁净的岩石。」（繁中同步修复）。 |
| `laraAndReed.inSacramentBeforeWeepingSisters.interaction1Line3`–`4` | 跨句破折号接句失配：「你该去洗洗眼——」「犀利无比」完全接不上；繁中更将 `fell an elk` 误作「看到麋鹿」 | 改为「你的眼神——」「——犀利无比，随便一箭就能射倒河对面的驼鹿！」（繁中同步修复为「隔著一條河都能一箭射倒麋鹿！」）。 |
| `theWeepingSisters.huntersCamp.interactLine4`–`10` | 简中把普通木桶 `barrel` 凭空脑补成「木桶怪」，毁掉了老猎人被木桶绊倒还嘴硬的父女调侃笑点；且 `lumber mill` / `mill` 混译为伐木场与磨坊 | 统一还原为「木桶」与「老伐木场」，保留冷幽默节奏。 |
| `makersSealGreavesPostQuest_1` / `_4` | 繁中 `_1` 已对齐官繁 `建造通達諾斯`，但 `_4` 的 `Maker's Study` 仍留着 `匠人書房` | 统一对齐官方建筑名：简中「匠人的研学屋」/ 繁中「建造通的研究室」。 |
| `gilesAndPetraShyCouple.strolling.interactLine6`–`7` | 原文 `And a w-`（嘴瓢险些说出 `wife`）被吞成「再有个…」「…再有个人陪我一起过」，重字且丢笑点 | 改为「再有个妻——」「……有个人陪我一起过。」 |
| `bresTheWhistler.interaction1`–`2` | 上句问「这支曲子」，下句接「最喜欢的一个」量词脱节 | 改为「...那是我最喜欢的一支。」 |

---

## 二、玩家性别标签 `<%g 男 | 女 %>` 与过场说话人前缀双向排雷

`<%g 男性文本 | 女性文本 %>` 绑定的是**玩家角色性别**，只有直接对玩家说话或指代玩家时才能使用。

### 常见双向错误
1. **误用（NPC 互怼/自言自语/固定性别角色）**：
   - 两个男守卫互怼（`rattiganGuards.eavesdropLine2`）误用 `<%g 你 | 妳 %>`，女号旁听时男守卫互相喊“妳”。
   - 芬利精神分裂吐槽另一个自己（`rareItemsMerchantFinley.prisonEavesdrop3` 斜体部分 `<i>...you don't have hands!</i>`）误用 `<%g`。
   - 过场中女儿对父亲说话（`odessaAndEllsworthWarRoom.warRoomLine2`）、铁匠训小学徒（`willAndFillmore.duringRootsThatBind.interactionLine2`）、守卫自述母亲的话（`seelon.interaction5`）、乞丐对狗说话（`tuvultTheBeggar.eavesdrop`）、奥尔登对神父哈里敬称（`AldenTheCaretaker.withOrison.jointInteractionLine4Alden`）均不可用 `<%g`。
2. **漏用（硬编码裸 `妳`/`你`）**：
   - 对玩家说话却硬编码裸 `妳`（如 `irmgardAndOdessaCinette.line3` 繁中 `歐德莎：妳找到她了。`），男号玩家会被叫“妳”。
3. **过场说话人前缀丢失**：
   - 英文带 `NAME: ` 的过场台词（如 `rattiganOpeningSewersLine4` 繁中），漏掉 `拉蒂根：` 会让玩家分不清是谁开口。

### 可复用自动化排查口径
每次审校后建议用 Node.js 跑三项快速扫描：
1. 在 `cinematics.*` / `*eavesdrop*` / `*joint*` / `*Couple*` / `*And*` 中筛查 **简繁 `<%g` 不对称** 且不含 `Cerim`/`Unspoken` 的条目，逐条核实说话人与受话人。
2. 全库扫描 `<%g` 之外的 **裸 `妳`**（尤其与另一语言存在 `<%g` 的条目对照）。
3. 扫描英文匹配 `/^[A-Z][A-Z ]{2,20}:\s/` 但简繁译文缺少开头 `角色名：` 前缀的过场字幕。

---

## 三、官方基础汉化包并非“免检区”，但严守“最小差量、不越界精修”

1. **绝不能只审 `overrides.jsonl`**：大量严重缺陷藏在官方原版直出文本中，必须合并覆盖表与官方原生语料通扫：
   - **英文已改而官中未同步**（`official_stale_after_en_change`）。
   - **旧稿脑补残留**：如 `meetingLaraAndReed.interactLine2` 简中凭空多出「我们俩只是在开玩笑，塞利姆。」。
   - **逻辑译反**：如 `primusBainbridge.firstInteraction.interact1Line6` 繁中把暗示“帮我解决逃兵我就暂时离岗放行”误译成「辭去我的職務」。
   - **俚语与习语直译崩坏**：`couldn't catch a cold` →「連感冒都釣不到」（应为「连条鱼都钓不上来」）；`a technicality` →「技术活」（实指“不过是走个形式/算不上要紧事”）；`blame us when they smell like shit` →「他們身上沾滿大便味」（主语错指）。
   - **语义顺手润错**：如 `dripping pissed`（烂醉如泥）繁中误译「氣炸了」。
2. **禁止为“润色”而推翻合理官译**：Delta 补丁的目标是纠错、补漏与统一术语；凡官译在完整上下文中自洽且符合既定规范的，应予放行（如 `silent one` 简中 `不言者`）。

---

## 四、高频语言与机制翻车清单（整合 Phase 1 / Phase 2 / 全量审校）

1. **歧义断句与叠词**：
   - `Shackle of the Younger Sibling`：「双子中年幼者的镣铐」（一眼读成“双子中年”）→ **「双生幼者的镣铐」**（繁：**雙生幼者的鐐銬**）。
   - 三字叠词结巴：「看看看守人」→ **「瞧瞧看守人」**。
2. **一词多义 / 粗口谐音 / 违和出戏**：
   - `plunderers`（曾误作「强奸犯」）→ **「掠夺者」**；`quarry`（曾误作「正在采石场」）→ **「正四处猎杀猎物」**；`with prejudice`（曾误作「纠正他的偏见」）→ **「毫不留情地解决他」**。
   - 避免粗口/出戏音译：`Farkle`（「法克尔」→「法尔克」）、`Etched Flyssa`（「蚀纹弗利萨刀」→「蚀纹弗莱萨刀」）、`Gristleborn`（「恶魔软骨」→「筋骨之裔」）、`Pyre Prayer`（「火葬祷言」→「葬火祷言」）、`hostile territory`（「敌占区」→「敌境」）。
   - 人物语气与语域一致：`the worst of us all` 形容狂徒用「最凶残的」而非「最坏的」；`grain` 总督备战不用土语「谷子」而用「粮食」；`summoned` 主教召见用「传召」而非「召唤」。
3. **战斗机制与数值零误差**：
   - 严格区分量词条件：**「至少 N」** vs **「恰好 N」** vs **「超过 N」**（如长矛 100 点专注、萨沃超过 3 层硬直）。
   - 严格区分倍率口径：`up to 350% damage`（最高为 350%）vs 额外提升 350%；`double the men`（守军加倍 = 2×，避免「增派双倍」= 3×）。
   - 区分计算基准与消耗（如「按最大专注计算治疗」不可写成暗示扣除专注的「转化」），分开表述**触发延迟 / 持续时间 / 冷却**。
   - 核对 `<style=Positive>` 与 `<style=Negative>` 配色语义，严防正负反转。
   - 清除暴露资产内部后缀的脏文本（如 `AfterFoodState`）。
4. **简繁体系独立维护（严禁直接简转繁）**：
   - 官简与官繁有各自稳定术语表，务必分别核对：
     - `Sacrament`：圣城 / 聖禮
     - `Pestilence`：灾疠 / 瘟疫（简中须与 `Plague` = 瘟疫严格区分）
     - `Maker Danos`：匠人达诺斯 / 建造通達諾斯
     - `Architecture Study`：建筑研学屋 / 建築研究室
     - `Tanth`：坦斯 / 壇斯
     - `Capercaillie`：官繁固定「雷鳥」（而非「松雞」）
   - 繁中拦截大陆用字（`倒霉 → 倒楣`、`永恒 → 永恆` 等），由 `ValidatePatch.exe --locale zh_tw` 强制阻断简体字残留。
5. **结构、标签与格式零容错**：
   - 富文本 `<color>`/`<b>`/`<i>`/`<style>`、样式宏 `[!s...][/s]`、图标宏 `[Stat...]`、占位符 `{0}`、性别标签 `<%g ... %>` 的名称/数量/顺序/闭合必须严格与英文对齐。
   - 区分真实换行 `\n` 与字面量 `\\n`（如部分 UI 弹窗与转录确认框）。
   - 残损铭文以完整版为底稿逐字对照，保留原本缺字与排版标签。

---

## 五、隐藏脱敏条目（32 位哈希键）与原生 `version.dll` 工程经验

1. **GUID 复用防张冠李戴**：
   - 从外部对照表回填隐藏物品哈希键时，必须校验 `!oldName || oldName.toLowerCase() === name.toLowerCase()`，避免官方复用 GUID 改名导致串名（例如 `largeInsightPotion` 曾复用 `largeAntidotePotion` / `大瓶解毒药剂`）。
   - 仅采纳 `hidden == 1`、`method == "asset"` 且**唯一候选**的高置信度条目，绝不盲目批量塞入低置信度多候选剧情台词。
2. **运行时早退门控（必须先查底层拦截点）**：
   - Open Beta 隐藏 `LocalizedMessage` 不仅将 13 种语言清空为 `""`，还置 `HiddenInThisBuild == true`（偏移 `+0x90`），在 `FromLocalizedMessage`、`NodeToCommands_Translation`、`ResolveText` 三处直接短路返回空串。
   - `version.dll` Hook **仅在 `msg.Id` 命中 `by_id` 时放行绕过**，未命中项保持原行为，确保不破坏有意留空的 UI 文本。
   - 隐藏条目在合并产物中保持 `en = ""` 防止污染 `by_en`，校验英文源文本时使用独立 `ref_en` 字段。

---

## 六、流水线、打包与 Windows PowerShell 5.1 避坑手册

1. **打包防陈旧 JSON（高发陷阱）**：
   - `mod/package_standalone.ps1` **默认读取 `mod/dist/NRFW_OpenBeta_ZH_Standalone/runtime_patch_delta.json`**，而不是 `kb/patches/open_beta/output/runtime_patch_delta.json`。
   - 每次重生成补丁后，**必须先复制覆盖 staging 目录（或显式传 `-PatchJsonPath`）再打包**，并比对 `output`、`staging` 与版本包三处 SHA256 完全一致。
2. **Windows PowerShell 5.1 已知陷阱**：
   - `ConvertFrom-Json` 对仅大小写不同的 JSON 键（如 `LOCKED` 与 `Locked`）直接报错；校验/读取运行时补丁 JSON 须使用 `tools/bin/Newtonsoft.Json.dll` 或 `node`。
   - `node -e "..."` 易被 PowerShell 剥离双引号导致语法错；多行脚本统一使用 `@' ... '@ | node` 管道传入。
   - `Newtonsoft.Json` 直接序列化 PowerShell 包装的 `OrderedDictionary` 可能退化为 `CliXml`；写 JSON 报告优先使用 `ConvertTo-Json -Depth 6`。
   - PowerShell 双引号字符串内嵌套索引 `JObject`（如 `"$($j['by_id'][$k])"`）可能打印为空，应先赋给独立变量或用 `[string]$j["by_id"][$k]` 拼接。
   - 执行本地 `.ps1` 脚本统一加 `-NoProfile -ExecutionPolicy Bypass -File`。
   - 注意 Windows PowerShell 5.1 不支持 `&&` / `||`，须用 `;` 并检查 `$LASTEXITCODE`。
   - 终端默认 `PATH` 若缺 `node`/`git`/`bash`/`gh`，按 [AGENTS.md](../AGENTS.md) 头部片段注入用户本地目录。
3. **每次修改后的最小闭环验证**：
   1. `MergePatch.exe`（full + `--delta-only`，携带两份 `--hidden-backfill`、`--overrides`、`--overrides-tw`、`--old-text-assets`、`--target-text-assets`），确认 `stale_rejected=0`。
   2. `ValidatePatch.exe` 对 `merged_patch.jsonl`（`zh_cn`）与 `merged_patch_zh_tw.jsonl`（`zh_tw`）均通过且 `new_errors=0`。
   3. 原子替换 `runtime_patch.json` / `runtime_patch_delta.json`，执行 `tools/inject_ui_hardcoded.ps1`。
   4. 同步 `runtime_patch_delta.json` 到 `mod/dist/NRFW_OpenBeta_ZH_Standalone/` → 执行 `mod/package_standalone.ps1 -Version vX.Y.Z` → 校验三处 SHA256 一致。
   5. 运行 `tools/run_self_tests.ps1`，确认 **全部回归测试通过**。
4. **边界与安全红线**：
   - 不递归扫描大型外部数据目录（只直读精确文件）。
   - Git 跟踪文件内严禁硬编码个人本机绝对路径（统一通过 CLI 参数或 `$env:NRFW_OPEN_BETA_DATA_DIR` 传入）。
   - 严禁将 `mod/dist/` 构建包或本地网盘 FID/Token 提交至 Git。

---

## 七、原生 `version.dll` 与 MelonLoader 0.7.x（`winmm.dll`）共存架构避坑

1. **根因：`UnityPlayer.dll` `GetProcAddress` IAT 覆盖冲突**：
   - `UnityPlayer.dll` 的 DLL 加载顺序为 `VERSION.dll`（本补丁）先于 `WINMM.dll`（MelonLoader 0.7.x 默认代理）。
   - 本补丁在 `DllMain` 中改写 `UnityPlayer.dll` 的 `GetProcAddress` IAT 槽位以拦截 `il2cpp_init`/`il2cpp_init_utf16`（无 MelonLoader 时的 Fast Path）；随后 MelonLoader 0.7.x 通过 `plthook_replace("GetProcAddress", ...)` 覆盖同一 IAT 槽位且不向原槽位链式转发，导致本补丁的 `Hook_Il2CppInit` 永不触发、MinHook 挂钩数为 0。
   - 卸载路径调用 `RestoreLoaderIatHooks()` 恢复 IAT 时，必须校验当前槽位指针仍等于自身钩子函数后再写回，严禁覆盖 MelonLoader 已接管的 `GetProcAddress` 槽位。
2. **硬红线：严禁使用 MinHook 对 `il2cpp_init` / `il2cpp_init_utf16` 做 Inline Hook**：
   - MelonLoader 底层使用 Dobby 对 `GameAssembly.dll!il2cpp_init` 植入 inline detour / trampoline；若本补丁再使用 MinHook 对同一导出函数做 inline hook，会与 Dobby trampoline 发生字节级覆盖冲突，引发启动崩溃或死锁。
3. **共存解法：无条件主线程消息泵 IAT 回退 + 后台看门狗**：
   - **无条件挂接消息泵 IAT**：在 `UnityPlayer.dll` 已加载或动态加载时，不以 `GameAssembly.dll` 是否存在为前提，直接挂接其 `USER32.dll` 消息泵 IAT（`PeekMessageW` / `PeekMessageA` / `GetMessageW`），并保持严格零静态 `USER32.dll` 导入（仅经 `EnsureUser32Api()` 按需延迟解析）。
   - **主线程安全回退（`OnMainThreadMessagePumpTick`）**：以 ~50ms 节流探测，先非阻塞校验 `g_patchReadyEvent` 已就绪，再依次确认 `GameAssembly.dll` 已加载、`il2cpp_domain_get()` 与 `il2cpp_thread_current()` 非空、优先确认当前线程持有 `UnityWndClass`（带安全宽限回退），并**先确认 `__forsaken` 程序集已注册**后才原子置位 `g_il2cppInitDone = 1` 并安装全部 MinHook；通过回退路径激活后立即排程 `InvokeRefreshBindings()` 与 `RefreshTrackedTmpTexts(true)` 刷新既有 UI 绑定。
   - **无短超时共存看门狗**：`JsonLoaderThread` 在完成 JSON 加载与 `version_chain.dll` 链式加载后，若 `g_il2cppInitDone == 0` 则以 250ms 周期持续轮询，负责补挂晚加载的 `UnityPlayer.dll` 消息泵 IAT 并在 15s / 60s / 180s 输出诊断里程碑；**严禁设置短超时提前放弃**（MelonLoader 首次运行 `Il2CppAssemblyGenerator` 常耗时 50–120+ 秒），一旦主线程完成初始化或收到卸载信号即于 250ms 内退出。
   - **部署门控区分版本**：`mod/deploy_standalone.ps1` 仅在游戏根目录同时存在 `MelonLoader/` 与 `winmm.dll` 时按 MelonLoader 0.7.x 共存模式放行；若仅有 `MelonLoader/` 而缺少 `winmm.dll`（旧版 0.6.x 使用 `version.dll` 会直接覆盖）或存在旧版 `Mods/NRFWChinesePatch.dll`，仍默认阻断并提示升级或清理。
4. **Windows x64 IL2CPP Hook 返回值 ABI 陷阱（严禁将 8 字节结构体返回值误声明为 `void`）**：
   - `Moon.Forsaken.LocalizationSystem::NodeToCommands_Translation` 实际返回 8 字节 `ValueType` 结构体 `StringCommandProcessing+CommandRange`（`int32_t Start; int32_t Length;`，Windows x64 ABI 经 `RAX` 返回），而非 `void`。
   - 若 Hook 误声明为 `void`，在无尾随清理代码的旧版中仅靠编译器偶然的尾调用优化（`jmp orig`）侥幸保住非隐藏分支的 `RAX`；一旦在调用 `orig` 后新增任何 RAII 析构（如 `ActiveHookScope` / `OrigCallScope` 或临界区释放），尾调用消除失效，`RAX` 立即被破坏，导致下游 `CommandRange.AsSpan` 在每条本地化文本上抛出 `ArgumentOutOfRangeException` 并引发主菜单初始化崩溃。
   - **硬规则**：所有 IL2CPP Hook 声明必须核对真实返回类型；返回 1/2/4/8 字节结构体的 Hook 一律声明为返回 `uint64_t`，在 RAII/临界区析构之前显式接收 `orig` 返回值再 `return`，并在安装 Hook 前通过 `il2cpp_method_get_return_type` + `il2cpp_class_from_type` + `il2cpp_class_value_size` 做运行时 `fits_reg` 校验（未来若结构体膨胀至 >8 字节或 3/5/6/7 字节启用隐藏 `sret` 指针，则安全跳过挂钩而非破坏栈帧）。
