# 《恶意不息 (No Rest for the Wicked)》汉化补丁分发与发版手册 (DISTRIBUTION.md)

本文档是本仓库发布《恶意不息》Open Beta 独立汉化补丁的**唯一权威发布流程（SOP）**，覆盖国内（夸克网盘永久链接）与海外（GitHub Release）双渠道发布标准。

---

## 一、环境约定与仓库边界

1. **运行环境（Windows PowerShell）**
   - 本机 `node`、`git`、`bash` 与 `gh` 位于用户本地目录；若终端默认 `PATH` 未包含，执行任何需要 `node`/`git`/`bash`/`gh` 的命令前先注入：
     ```powershell
     $env:PATH = "$env:LOCALAPPDATA\Programs\nodejs;$env:LOCALAPPDATA\Programs\Git\cmd;$env:LOCALAPPDATA\Programs\Git\bin;$env:LOCALAPPDATA\Programs\gh\bin;" + $env:PATH
     ```
2. **Git 仓库边界**
   - `mod/dist/` 目录已在 `.gitignore` 中忽略（包含构建包、图文渲染图、PDF、发布缓存及网盘状态记录 `mod/dist/quark_release_state.json`），**严禁将二进制构建包或任何内部网盘状态/ID 提交进 Git 仓库**。
   - 公开版本号与代码来源以 `mod/native_proxy/nrfw_patch.cpp` 中的 `kProxyVersion` 及仓库 `README.md` 为准。

---

## 二、双渠道发布分工

| 渠道 | 受众 | 发布位置 | 核心原则 |
| :--- | :--- | :--- | :--- |
| **国内渠道** | 国内玩家 | **夸克网盘唯一永久公开链接**<br>https://pan.quark.cn/s/41f4b68413eb | 公开、无提取码、永久有效。**严禁每次新建分享链接**，只替换固定共享文件夹内的内容，确保玩家收藏一个链接永远拿到最新版。 |
| **海外渠道** | 海外玩家 / GitHub 用户 | **GitHub Release**<br>https://github.com/Venompool888/nrfw-zh/releases | 同步更新 `README.md`、推送 `main` 与带注释标签 `vX.Y.Z`，并在 GitHub Releases 发布 `.zip` 与 `RELEASE_NOTES_vX.Y.Z.md`。 |

---

## 三、夸克网盘“超级傻瓜式”固定目录规范

网盘内通过**私有工作区 + 固定公开共享根目录**实现无冲突自动轮换（规避直接删除限制，同时杜绝覆盖产生 `(1)` 后缀）：

```text
夸克网盘/恶意不息汉化_发布管理/                        （私有工作区，不对外分享）
├── _已下架旧文件归档/                                （私有归档区：发新版时移入旧版目录）
│   └── v0.2.8/ ...
│
└── 恶意不息_职业公测_汉化补丁/                        ⭐【唯一永久公开分享链接指向此文件夹】
    ├── 【第一步先点我】vX.Y.Z_傻瓜式安装说明书.pdf      （第 1 层仅保留这 1 份置顶 NRFW 风格 PDF 说明）
    └── 点我下载_当前最新_vX.Y.Z/                      （第 1 层仅保留这 1 个文件夹）
        ├── 01_不会装点这里看图（4K图文教程+PDF+示例图）/
        │   ├── [极度易错必看]不要放进这个 NoRestForTheWicked_Data 目录里面.png
        │   ├── 01_一图看懂安装_4K高清.png
        │   ├── 02_游戏根目录放完长这样_示例图.png
        │   ├── 03_完整图文安装说明书.pdf
        │   ├── 04_vX.Y.Z_详细更新日志.pdf
        │   └── NRFW_OpenBeta_ZH_vX.Y.Z_Standalone.zip     （新手看完图直接就近下载，不必返回上一层）
        ├── 02_老玩家升级专用（免解压直接覆盖）/
        │   ├── 00_老玩家看我_升级说明.pdf
        │   ├── runtime_patch_delta.json
        │   └── version.dll
        └── NRFW_OpenBeta_ZH_vX.Y.Z_Standalone.zip     （新玩家唯一首选压缩包）
```

> **设计铁律**：
> 1. 分享链接点进去只能看到**1 个文件夹 + 1 份说明书**，且所有文件名、目录名、说明书内的指引与版本号 `vX.Y.Z` 必须 100% 一致。
> 2. 说明书内容遵循**傻瓜式三步引导**：第一步点旁边唯一文件夹 → 第二步拿走对应文件（新玩家下整包 zip；老玩家进 `02_` 免解压覆盖） → 第三步 10 秒复制进游戏根目录。
> 3. 每版从 `mod/assets/quark_manual/` 原样复制固定的 `[极度易错必看]` PNG 到 `01_` 图文区，不加版本号。图中框选上一级 `NoRestForTheWicked`，红字提醒把 `version.dll` 和 `runtime_patch_delta.json` 放在 `NoRestForTheWicked.exe` 同级，切勿放进 `NoRestForTheWicked_Data`。

---

## 四、标准发版五步工作流（每次发版按序执行）

### Step 1：版本核对、构建与质量门禁
1. 更新 `mod/native_proxy/nrfw_patch.cpp` 中的 `kProxyVersion`（格式 `vX.Y.Z-standalone`），如有界面文案/布局调整同步检查 `mod/assets/guide_vertical_template.html`、`mod/assets/guide_4k_template.html`、`mod/assets/quark_manual/manual_template.html`、`mod/assets/quark_manual/quick_upgrade_template.html` 与 `mod/assets/player_tools/`。
2. 依次运行构建、校验与测试门禁（均须 0 错误通过）：
   ```powershell
   powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\build_tools.ps1
   powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\run_self_tests.ps1
   powershell -NoProfile -ExecutionPolicy Bypass -File .\mod\native_proxy\build_proxy.ps1
   powershell -NoProfile -ExecutionPolicy Bypass -File .\mod\package_standalone.ps1 -Version vX.Y.Z
   ```
   - `package_standalone.ps1` 会将 `version.dll`、`runtime_patch_delta.json`、`使用说明.txt`、`示例图.png`、`[极度易错必看]不要放进这个 NoRestForTheWicked_Data 目录里面.png`、`SteamDeck启动选项_点开复制.txt`、图文 PDF 与 4K PNG 统一打包进 `NRFW_OpenBeta_ZH_vX.Y.Z_Standalone.zip`（共 8 个纯发布文件，不夹带 `.bat`/`.sh` 脚本）。
   - 如本次涉及补丁词条合并/重生成，发版前务必确认 `ValidatePatch.exe` 全量校验 0 结构/术语错误。
3. 编写并核对 `mod/dist/RELEASE_NOTES_vX.Y.Z.md`，确保文内字节数与 SHA-256 与 `package_standalone.ps1` 输出完全一致。

### Step 2：生成夸克傻瓜式上传目录（含 NRFW 风格 PDF 手册）
运行仓库内的专用打包脚本 [tools/stage_quark_release.ps1](tools/stage_quark_release.ps1)（调用 `mod/assets/quark_manual/` 模板）生成网盘上传目录 `mod/dist/quark_stage_vX.Y.Z/`：
```powershell
# 若本次 version.dll 与上一版本完全一致，务必加上 -PrevDllCompatibleVersion（例如 -PrevDllCompatibleVersion v0.2.9）
powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\stage_quark_release.ps1 -Version vX.Y.Z -PrevDllCompatibleVersion v<上一兼容版>

# 若本次更新了 version.dll，省略 -PrevDllCompatibleVersion 即可
powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\stage_quark_release.ps1 -Version vX.Y.Z
```
核对生成结果：
- 顶级目录严格只有 `【第一步先点我】vX.Y.Z_傻瓜式安装说明书.pdf` 与 `点我下载_当前最新_vX.Y.Z` 两项；
- `01_` 图文区应有 6 个文件，其中固定纠错 PNG 的名称和内容须与源图一致。PowerShell 读取含方括号的文件名时使用 `-LiteralPath`。
- 校验输出中的 `ZIP_SHA256`、`DLL_SHA256`、`JSON_SHA256` 与 `RELEASE_NOTES_vX.Y.Z.md` 一致。

### Step 3：国内渠道更新（夸克网盘）
> **操作 `quarkclouddrive` Skill 强制规则**：
> - 每次用户新输入后首次调用夸克 CLI 前，必须在 Skill 目录运行一次 `bash scripts/install.sh`，根据 `install_result` 中的 `updated` 字段决定紧接着的业务命令是否携带 `--skill-updated`；
> - 所有子命令必须传入逐字原样的 `--session-input "<用户原话>"` 与同对话复用的 `--session-id "<unix时间戳>-<6位随机字母数字>"`；
> - 严禁读取 `scripts/quark-drive.cjs` 源码；严禁在未明确指定根目录时自动补充 `--parent-fid 0`；
> - 命令返回非空 `notice.text` 时，必须在最终回复末尾另起一段完整原样展示；
> - 严禁在用户可见回复中暴露内部文件/目录 ID、接口字段名或脚本路径；
> - 若遇未登录或授权过期，先展示返回的 `msg` 再调用 `login`；登录成功后必须完整展示 `membership-benefits.md` 表格及权益链接（如有）。

执行步骤：
1. **定位云端发布目录**：读取本地 `mod/dist/quark_release_state.json`。若该文件不存在（如换机/清理过 `mod/dist`），使用 `search --search-type dir --stdout-only` 搜索 `恶意不息_职业公测_汉化补丁` 与 `_已下架旧文件归档` 定位目录，并先用 `browse --all` 获取当前共享文件夹内的旧版条目。**绝对不要创建新的分享链接**。
2. **归档上一版本文件**：
   - 在 `_已下架旧文件归档/` 下创建以旧版本号命名的子目录（如 `v0.2.9`）；
   - 使用 `move` 将 `恶意不息_职业公测_汉化补丁/` 内现有的旧版说明书与旧版文件夹全部移入该归档子目录，确保共享目录被清空且无残留文件。
3. **上传最新版本文件**：
   - 使用 `upload` 将 `mod/dist/quark_stage_vX.Y.Z/` 内的两项（`点我下载_当前最新_vX.Y.Z` 与 `【第一步先点我】vX.Y.Z_傻瓜式安装说明书.pdf`）上传到 `恶意不息_职业公测_汉化补丁/` 目录。
4. **逐层核验永久分享链接**：
   - 使用 `share-detail --url "https://pan.quark.cn/s/41f4b68413eb"` 逐层检查：
     - 第 0 层：仅展示文件夹 `恶意不息_职业公测_汉化补丁`；
     - 第 1 层：严格只有 `点我下载_当前最新_vX.Y.Z` 与 `【第一步先点我】vX.Y.Z_傻瓜式安装说明书.pdf` 两项；
     - 第 2 层：包含 `01_不会装点这里看图（4K图文教程+PDF+示例图）`、`02_老玩家升级专用（免解压直接覆盖）` 及 `NRFW_OpenBeta_ZH_vX.Y.Z_Standalone.zip`；
     - 第 3 层：确认新手图文区内 6 个文件（固定纠错 PNG、4 个教程/日志文件、1 个补丁 zip 副本）和老玩家升级区 3 个文件全部存在且字节数无误。
5. **回写本地状态文件**：更新 `mod/dist/quark_release_state.json` 的 `current_version`、`current_top_items` 与 `updated_at`。

### Step 4：海外渠道发布（GitHub Release）
1. 更新仓库根目录 `README.md` 中的当前版本号、功能亮点及安装/升级说明（确保不写入任何私有网盘 ID 或敏感信息）。
2. 提交并推送至 GitHub `main` 分支及 tag：
   ```powershell
   git status -s
   git add README.md AGENTS.md DISTRIBUTION.md .agents/ tools/ kb/ mod/
   git commit -m "Release vX.Y.Z: <一句话摘要>"
   git push origin main
   git tag -a vX.Y.Z -m "Release vX.Y.Z"
   git push origin vX.Y.Z
   ```
   *(注：`git add` 时先用 `git status -s` 核对变更，切勿误加未跟踪临时文件；`.gitignore` 已自动排除 `mod/dist/`。)*
3. 发布 GitHub Release（`Venompool888/nrfw-zh`）：
   - **双边同步铁律**：每次发版必须**同步完成夸克网盘与 GitHub Release 两边发布**（仅推送 `tag` 不会自动创建 Release），两者全部核验通过后方可宣告发版完成。
   - **若本机已安装并登录 `gh` CLI**（如默认 `PATH` 未找到，先注入 `$env:LOCALAPPDATA\Programs\gh\bin` 或检查 WinGet 安装路径 `%LOCALAPPDATA%\Microsoft\WinGet\Packages\GitHub.cli_*\bin\gh.exe`）：
     ```powershell
     gh release create vX.Y.Z ".\mod\dist\NRFW_OpenBeta_ZH_vX.Y.Z_Standalone.zip" --title "vX.Y.Z - <简短标题>" --notes-file ".\mod\dist\RELEASE_NOTES_vX.Y.Z.md" --latest
     ```
   - **若本机未安装 `gh` CLI**：完成 `git push origin vX.Y.Z` 后，向用户提供一键发布入口：
     - 打开 `https://github.com/Venompool888/nrfw-zh/releases/new?tag=vX.Y.Z`
     - 粘贴 `mod/dist/RELEASE_NOTES_vX.Y.Z.md` 正文，附上传 `mod/dist/NRFW_OpenBeta_ZH_vX.Y.Z_Standalone.zip`，点击 Publish release。

### Step 5：输出发版交付汇总与玩家公告文案
全部渠道确认就绪后，向用户汇报：
1. 本次校验摘要（自测通过数、核心产物字节数与 SHA-256、夸克分享逐层校验结果、GitHub tag/Release 状态）；
2. 可直接复制群发/发帖的发布文案模板：
   - **国内发布文案模板**：
     > 《恶意不息》职业公测（Open Beta）独立汉化优化补丁已更新至 **vX.Y.Z**（免 MelonLoader / 零依赖 / 1 秒装卸，支持 Windows 与 Steam Deck）
     > - 本版亮点：<1~2 句核心更新>
     > - 永久更新网盘链接（收藏这一个即可，每次直接打开本链接都是最新版，切勿从旧转存下载）：https://pan.quark.cn/s/41f4b68413eb
     > - 安装方法：点进链接先看置顶《傻瓜式安装说明书》，再点旁边文件夹拿对应文件即可（只复制 `version.dll` 与 `runtime_patch_delta.json` 到 `NoRestForTheWicked.exe` 同级目录）。
   - **Bilibili 视频简介 & 置顶评论模板（发视频时务必同步贴出，避免“简介啥也没有”）**：
     > **【B站简介 / 置顶评论可直接复制】**
     > 《恶意不息》职业公测（Open Beta）简繁双语汉化优化补丁 **vX.Y.Z**（适配 BuildID XXXXX）
     > • 国内永久网盘（无提取码，以后原地更新，收藏这一个就行，别从自己旧转存下）：https://pan.quark.cn/s/41f4b68413eb
     > • 海外 GitHub 分流（含源码与校验）：https://github.com/Venompool888/nrfw-zh/releases/tag/vX.Y.Z
     >
     > **【10 秒安装 & 防踩坑必看】**
     > 1. 仅限 **Steam Open Beta 职业公测版**（不是旧版 EA）；
     > 2. 把压缩包里的 `version.dll` 和 `runtime_patch_delta.json` 复制到 `NoRestForTheWicked.exe` 同级目录，**千万别放进 `NoRestForTheWicked_Data` 子目录**！
     > 3. 进游戏主菜单看到版本号旁出现 `汉化优化 vX.Y.Z` 角标即成功；补丁默认自动启用（已取消 `F8` / `F9` 热键占用，不冲突游戏按键）；
     > 4. Steam Deck 玩家可用包内 `SteamDeck启动选项_点开复制.txt`（免手打第一行）；多 `version.dll` Mod 共存可将对方改名为 `version_chain.dll` 同放根目录。
   - **海外发布位置**：
     > https://github.com/Venompool888/nrfw-zh/releases/tag/vX.Y.Z
