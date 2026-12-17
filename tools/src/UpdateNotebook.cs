using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text;
using Newtonsoft.Json;

namespace NrfwTools
{
    public class SourceLoc
    {
        [JsonProperty("bundle")] public string Bundle { get; set; }
        [JsonProperty("serialized_file")] public string SerializedFile { get; set; }
        [JsonProperty("path_id")] public long PathId { get; set; }
        [JsonProperty("asset_name")] public string AssetName { get; set; }
    }

    public class FuzzyHit
    {
        [JsonProperty("id")] public string Id { get; set; }
        [JsonProperty("en")] public string En { get; set; }
        [JsonProperty("zh_cn")] public string ZhCn { get; set; }
        [JsonProperty("score")] public double Score { get; set; }
    }

    public class GlossaryMatch
    {
        [JsonProperty("en")] public string En { get; set; }
        [JsonProperty("zh_cn")] public string ZhCn { get; set; }
        [JsonProperty("domain")] public string Domain { get; set; }
        [JsonProperty("notes")] public string Notes { get; set; }
    }

    public class ToTranslateInput
    {
        [JsonProperty("id")] public string Id { get; set; }
        [JsonProperty("category")] public string Category { get; set; }
        [JsonProperty("asset_name")] public string AssetName { get; set; }
        [JsonProperty("tier")] public string Tier { get; set; }
        [JsonProperty("flag")] public string Flag { get; set; }
        [JsonProperty("en")] public string En { get; set; }
        [JsonProperty("old_en")] public string OldEn { get; set; }
        [JsonProperty("old_zh_cn")] public string OldZhCn { get; set; }
        [JsonProperty("official_zh_cn")] public string OfficialZhCn { get; set; }
        [JsonProperty("prev_override_en")] public string PrevOverrideEn { get; set; }
        [JsonProperty("prev_override_zh_cn")] public string PrevOverrideZhCn { get; set; }
        [JsonProperty("candidates")] public List<FuzzyHit> Candidates { get; set; }
        [JsonProperty("matched_glossary")] public List<GlossaryMatch> MatchedGlossary { get; set; }
        [JsonProperty("sources")] public List<SourceLoc> Sources { get; set; }
    }

    public class AiOutputInput
    {
        [JsonProperty("id")] public string Id { get; set; }
        [JsonProperty("en")] public string En { get; set; }
        [JsonProperty("zh_cn")] public string ZhCn { get; set; }
        [JsonProperty("uncertain")] public bool? Uncertain { get; set; }
        [JsonProperty("uncertain_reason")] public string UncertainReason { get; set; }
    }

    public class RuntimeLogInput
    {
        [JsonProperty("ts")] public string Ts { get; set; }
        [JsonProperty("kind")] public string Kind { get; set; }
        [JsonProperty("id")] public string Id { get; set; }
        [JsonProperty("asset_name")] public string AssetName { get; set; }
        [JsonProperty("en")] public string En { get; set; }
    }

    public class NotebookEntry
    {
        [JsonProperty("id")] public string Id { get; set; }
        [JsonProperty("en")] public string En { get; set; }
        [JsonProperty("tentative_zh_cn")] public string TentativeZhCn { get; set; }
        [JsonProperty("reason")] public string Reason { get; set; }
        [JsonProperty("reason_detail")] public string ReasonDetail { get; set; }
        [JsonProperty("likely_location")] public string LikelyLocation { get; set; }
        [JsonProperty("bundle_hint")] public string BundleHint { get; set; }
        [JsonProperty("clues")] public List<string> Clues { get; set; }
        [JsonProperty("search_tips")] public string SearchTips { get; set; }
        [JsonProperty("status")] public string Status { get; set; }
        [JsonProperty("notes")] public string Notes { get; set; }
        [JsonProperty("updated_at_utc")] public string UpdatedAtUtc { get; set; }
    }

    class Program
    {
        static readonly UTF8Encoding Utf8NoBom = new UTF8Encoding(false);
        static readonly UTF8Encoding Utf8Bom = new UTF8Encoding(true);

        static int Main(string[] args)
        {
            string notebookPath = null;
            string toTranslatePath = null;
            string aiOutputPath = null;
            string runtimeLogPath = null;
            string outMdPath = null;
            string outTsvPath = null;

            for (int i = 0; i < args.Length; i++)
            {
                if (args[i] == "--notebook" && i + 1 < args.Length) notebookPath = args[++i];
                else if (args[i] == "--to-translate" && i + 1 < args.Length) toTranslatePath = args[++i];
                else if (args[i] == "--ai-output" && i + 1 < args.Length) aiOutputPath = args[++i];
                else if (args[i] == "--runtime-log" && i + 1 < args.Length) runtimeLogPath = args[++i];
                else if (args[i] == "--out-md" && i + 1 < args.Length) outMdPath = args[++i];
                else if (args[i] == "--out-tsv" && i + 1 < args.Length) outTsvPath = args[++i];
            }

            if (string.IsNullOrEmpty(notebookPath))
            {
                Console.Error.WriteLine("Usage: UpdateNotebook.exe --notebook <review_notebook.jsonl> [--to-translate <file.jsonl>] [--ai-output <file.jsonl>] [--runtime-log <file.log>] [--out-md <file.md>] [--out-tsv <file.tsv>]");
                return 1;
            }

            var notebook = new Dictionary<string, NotebookEntry>(StringComparer.Ordinal);
            if (File.Exists(notebookPath))
            {
                using (var sr = new StreamReader(notebookPath, Utf8NoBom))
                {
                    string line;
                    while ((line = sr.ReadLine()) != null)
                    {
                        if (string.IsNullOrWhiteSpace(line)) continue;
                        var item = JsonConvert.DeserializeObject<NotebookEntry>(line);
                        if (item == null || string.IsNullOrWhiteSpace(item.Id)) continue;
                        if (item.Clues == null) item.Clues = new List<string>();
                        if (string.IsNullOrWhiteSpace(item.Status)) item.Status = "open";
                        notebook[item.Id] = item;
                    }
                }
            }

            int added = 0;
            int updated = 0;

            // 1. Harvest from to_translate.jsonl
            if (!string.IsNullOrEmpty(toTranslatePath) && File.Exists(toTranslatePath))
            {
                using (var sr = new StreamReader(toTranslatePath, Utf8NoBom))
                {
                    string line;
                    while ((line = sr.ReadLine()) != null)
                    {
                        if (string.IsNullOrWhiteSpace(line)) continue;
                        var tt = JsonConvert.DeserializeObject<ToTranslateInput>(line);
                        if (tt == null || string.IsNullOrWhiteSpace(tt.Id)) continue;

                        string reason = null;
                        string reasonDetail = null;

                        if (tt.Flag == "official_stale_after_en_change")
                        {
                            reason = "official_stale_en_changed";
                            reasonDetail = "Open Beta 英文已变动但官中基础包仍沿用旧公测译文，高度疑似漏更新或数值/机制错译";
                        }
                        else if (tt.Flag == "needs_proofread_divergence")
                        {
                            reason = "official_diverged_from_tm";
                            reasonDetail = "官中基础包译法与旧公测同英文译法不一致，需核对是否术语漂移或官方优化";
                        }
                        else if (tt.Flag == "needs_disambiguation")
                        {
                            reason = "ambiguous_homonym";
                            reasonDetail = "同英文存在多个不同官中译法，需结合位置消歧";
                        }
                        else if (tt.Id.StartsWith("needsReview.", StringComparison.OrdinalIgnoreCase))
                        {
                            reason = "needs_review_key";
                            reasonDetail = "属于 needsReview.* 键，位置与用途尚未定型，需游戏内核对";
                        }
                        else if (!string.IsNullOrWhiteSpace(tt.En))
                        {
                            int words = tt.En.Trim().Split(new[] { ' ', '\t', '\n', '\r' }, StringSplitOptions.RemoveEmptyEntries).Length;
                            if (tt.En.Trim().Length <= 22 && words <= 3 && string.IsNullOrWhiteSpace(tt.OldZhCn))
                            {
                                reason = "short_no_context";
                                reasonDetail = "超短孤立短语/单词（<=3词），缺上下文易拿不准";
                            }
                        }

                        if (reason == null) continue;

                        var clues = BuildClues(tt);
                        string bundleHint = BuildBundleHint(tt.Sources);
                        string likelyLoc = InferLikelyLocation(tt.Id, tt.AssetName);
                        string searchTips = InferSearchTips(tt.Id, tt.En, tt.Sources);
                        string tentativeZh = tt.Flag == "official_stale_after_en_change" ? "" : (tt.OfficialZhCn ?? "");

                        UpsertEntry(
                            notebook,
                            tt.Id,
                            tt.En ?? "",
                            tentativeZh,
                            reason,
                            reasonDetail,
                            likelyLoc,
                            bundleHint,
                            clues,
                            searchTips,
                            ref added,
                            ref updated);
                    }
                }
            }

            // 2. Harvest from AI batch output (lines marked "uncertain": true)
            if (!string.IsNullOrEmpty(aiOutputPath) && File.Exists(aiOutputPath))
            {
                using (var sr = new StreamReader(aiOutputPath, Utf8NoBom))
                {
                    string line;
                    while ((line = sr.ReadLine()) != null)
                    {
                        if (string.IsNullOrWhiteSpace(line)) continue;
                        var ai = JsonConvert.DeserializeObject<AiOutputInput>(line);
                        if (ai == null || string.IsNullOrWhiteSpace(ai.Id) || ai.Uncertain != true) continue;

                        string likelyLoc = InferLikelyLocation(ai.Id, "");
                        string searchTips = InferSearchTips(ai.Id, ai.En, null);
                        string detail = !string.IsNullOrWhiteSpace(ai.UncertainReason)
                            ? ai.UncertainReason
                            : "AI 标注该条目译法拿不准，建议去游戏内确认语境";

                        UpsertEntry(
                            notebook,
                            ai.Id,
                            ai.En ?? "",
                            ai.ZhCn ?? "",
                            "ai_uncertain",
                            detail,
                            likelyLoc,
                            "",
                            new List<string> { "AI 暂定译法: " + (ai.ZhCn ?? "") },
                            searchTips,
                            ref added,
                            ref updated);
                    }
                }
            }

            // 3. Harvest from runtime untranslated log
            if (!string.IsNullOrEmpty(runtimeLogPath) && File.Exists(runtimeLogPath))
            {
                using (var sr = new StreamReader(runtimeLogPath, Utf8NoBom))
                {
                    string line;
                    while ((line = sr.ReadLine()) != null)
                    {
                        if (string.IsNullOrWhiteSpace(line)) continue;
                        var rt = JsonConvert.DeserializeObject<RuntimeLogInput>(line);
                        if (rt == null) continue;
                        string id = !string.IsNullOrWhiteSpace(rt.Id) ? rt.Id : ("__runtime__:" + (rt.AssetName ?? ""));
                        if (string.IsNullOrWhiteSpace(id)) continue;

                        string likelyLoc = InferLikelyLocation(id, rt.AssetName);
                        string searchTips = InferSearchTips(id, rt.En, null);

                        UpsertEntry(
                            notebook,
                            id,
                            rt.En ?? "",
                            "",
                            "runtime_caught",
                            "实机运行时未命中补丁字典（" + (rt.Kind ?? "LocalizedMessage") + "）",
                            likelyLoc,
                            "runtime_log",
                            new List<string> { "捕获时间: " + (rt.Ts ?? "") },
                            searchTips,
                            ref added,
                            ref updated);
                    }
                }
            }

            // Ensure existing entries also have location/tips populated if blank
            foreach (var e in notebook.Values)
            {
                if (string.IsNullOrWhiteSpace(e.LikelyLocation))
                    e.LikelyLocation = InferLikelyLocation(e.Id, "");
                if (string.IsNullOrWhiteSpace(e.SearchTips))
                    e.SearchTips = InferSearchTips(e.Id, e.En, null);
            }

            var ordered = notebook.Values
                .OrderBy(e => e.Status == "open" ? 0 : 1)
                .ThenBy(e => e.LikelyLocation, StringComparer.Ordinal)
                .ThenBy(e => e.Id, StringComparer.Ordinal)
                .ToList();

            string nbDir = Path.GetDirectoryName(notebookPath);
            if (!string.IsNullOrEmpty(nbDir)) Directory.CreateDirectory(nbDir);
            using (var sw = new StreamWriter(notebookPath, false, Utf8NoBom))
            {
                foreach (var e in ordered)
                    sw.WriteLine(JsonConvert.SerializeObject(e));
            }

            if (!string.IsNullOrEmpty(outMdPath))
                WriteMarkdown(outMdPath, ordered);

            if (!string.IsNullOrEmpty(outTsvPath))
                WriteTsv(outTsvPath, ordered);

            int openCount = ordered.Count(e => e.Status == "open");
            int resolvedCount = ordered.Count(e => e.Status == "resolved");
            Console.WriteLine(string.Format(
                "Notebook updated: total={0} (open={1}, resolved={2}), added={3}, updated={4}",
                ordered.Count, openCount, resolvedCount, added, updated));

            return 0;
        }

        static void UpsertEntry(
            Dictionary<string, NotebookEntry> notebook,
            string id,
            string en,
            string tentativeZh,
            string reason,
            string reasonDetail,
            string likelyLocation,
            string bundleHint,
            List<string> clues,
            string searchTips,
            ref int added,
            ref int updated)
        {
            NotebookEntry existing;
            if (!notebook.TryGetValue(id, out existing))
            {
                notebook[id] = new NotebookEntry
                {
                    Id = id,
                    En = en,
                    TentativeZhCn = tentativeZh ?? "",
                    Reason = reason,
                    ReasonDetail = reasonDetail,
                    LikelyLocation = likelyLocation,
                    BundleHint = bundleHint ?? "",
                    Clues = clues ?? new List<string>(),
                    SearchTips = searchTips,
                    Status = "open",
                    Notes = "",
                    UpdatedAtUtc = DateTime.UtcNow.ToString("o")
                };
                added++;
                return;
            }

            // Never overwrite resolved status or existing human notes/tentative translation
            if (existing.Status == "resolved")
                return;

            bool changed = false;
            if (string.IsNullOrWhiteSpace(existing.En) && !string.IsNullOrWhiteSpace(en))
            {
                existing.En = en;
                changed = true;
            }
            if (string.IsNullOrWhiteSpace(existing.TentativeZhCn) && !string.IsNullOrWhiteSpace(tentativeZh))
            {
                existing.TentativeZhCn = tentativeZh;
                changed = true;
            }
            if (string.IsNullOrWhiteSpace(existing.BundleHint) && !string.IsNullOrWhiteSpace(bundleHint))
            {
                existing.BundleHint = bundleHint;
                changed = true;
            }
            if (string.IsNullOrWhiteSpace(existing.ReasonDetail) && !string.IsNullOrWhiteSpace(reasonDetail))
            {
                existing.ReasonDetail = reasonDetail;
                changed = true;
            }
            if (clues != null)
            {
                if (existing.Clues == null) existing.Clues = new List<string>();
                foreach (var c in clues)
                {
                    if (!string.IsNullOrWhiteSpace(c) && !existing.Clues.Contains(c))
                    {
                        existing.Clues.Add(c);
                        changed = true;
                    }
                }
            }
            if (changed)
            {
                existing.UpdatedAtUtc = DateTime.UtcNow.ToString("o");
                updated++;
            }
        }

        static List<string> BuildClues(ToTranslateInput tt)
        {
            var clues = new List<string>();
            if (!string.IsNullOrWhiteSpace(tt.OfficialZhCn))
                clues.Add("官中基础包译文: " + tt.OfficialZhCn);
            if (!string.IsNullOrWhiteSpace(tt.OldZhCn))
                clues.Add(string.Format("旧公测译文: {0} (旧EN: {1})", tt.OldZhCn, tt.OldEn ?? ""));
            if (!string.IsNullOrWhiteSpace(tt.PrevOverrideZhCn))
                clues.Add(string.Format("上轮Open Beta译文: {0} (旧EN: {1})", tt.PrevOverrideZhCn, tt.PrevOverrideEn ?? ""));
            if (tt.Candidates != null && tt.Candidates.Count > 0)
            {
                foreach (var c in tt.Candidates.Take(3))
                    clues.Add(string.Format("参考[{0:0.00}] {1} => {2} ({3})", c.Score, c.En, c.ZhCn, c.Id));
            }
            if (tt.MatchedGlossary != null && tt.MatchedGlossary.Count > 0)
            {
                clues.Add("命中词汇: " + string.Join("; ", tt.MatchedGlossary.Select(g => g.En + "=" + g.ZhCn)));
            }
            return clues;
        }

        static string BuildBundleHint(List<SourceLoc> sources)
        {
            if (sources == null || sources.Count == 0) return "";
            var hints = new List<string>();
            foreach (var s in sources)
            {
                string b = s.Bundle ?? "";
                string role = "";
                if (b.StartsWith("qdb_assets_all", StringComparison.OrdinalIgnoreCase)) role = "qdb_assets_all(核心数据表)";
                else if (b.StartsWith("static_scenes_all", StringComparison.OrdinalIgnoreCase)) role = "static_scenes_all(全局常驻UI/主菜单)";
                else if (b.StartsWith("static_assets_all", StringComparison.OrdinalIgnoreCase)) role = "static_assets_all(静态配置表)";
                else if (b.StartsWith("world_scenes_all", StringComparison.OrdinalIgnoreCase)) role = "world_scenes_all(大世界场景)";
                else if (b.StartsWith("pooled_prefabs_assets_all", StringComparison.OrdinalIgnoreCase)) role = "pooled_prefabs_assets_all(通用UI/交互预制体)";
                else if (b.StartsWith("duplicateassetisolation", StringComparison.OrdinalIgnoreCase)) role = "duplicateassetisolation(共享资源)";
                else if (b == "resources.assets") role = "resources.assets(成就/启动资源)";
                else role = b;

                if (!string.IsNullOrEmpty(role) && !hints.Contains(role))
                    hints.Add(role);
            }
            return string.Join(", ", hints);
        }

        static string InferLikelyLocation(string id, string assetName)
        {
            if (string.IsNullOrEmpty(id)) return "未知位置（按 asset_name 或运行时捕获核对）";
            string lower = id.ToLowerInvariant();

            if (lower.StartsWith("classes.") || lower.Contains("classscreen"))
                return "职业选择 / 职业特质界面";
            if (lower.StartsWith("ui.settings."))
                return "游戏设置界面（画面 / 音频 / 按键）";
            if (lower.StartsWith("ui.stats."))
                return "角色属性与数值面板";
            if (lower.StartsWith("ui.boonscreen.") || lower.StartsWith("boons."))
                return "塞利姆试炼 · 恩赐/回声选择界面";
            if (lower.StartsWith("ui.activityscreen.") || lower.StartsWith("ui.activityvendorscreen."))
                return "悬赏与挑战界面（兰道夫队长）";
            if (lower.StartsWith("ui.realmdiary."))
                return "国度日志界面";
            if (lower.StartsWith("ui.realmsscreen."))
                return "主菜单 · 国度选择 / 联机界面";
            if (lower.StartsWith("ui.tutorials.") || lower.StartsWith("ui.hints."))
                return "新手引导 / 屏幕提示 / 交互按键提示";
            if (lower.StartsWith("ui.common."))
                return "通用 UI 按钮 / 弹窗标签（多处界面复用）";
            if (lower.StartsWith("ui."))
                return "游戏 UI 界面（" + ExtractSegment(id, 1) + "）";
            if (lower.StartsWith("items.gear.weapons.") || lower.StartsWith("items.gear.armor."))
                return "装备栏 / 掉落装备详情 / 铁匠铺";
            if (lower.StartsWith("items.runes.") || lower.StartsWith("enchantments."))
                return "附魔商店（埃莉诺） / 武器符文与词条面板";
            if (lower.StartsWith("items.houseitems."))
                return "圣城房屋与家具布置界面";
            if (lower.StartsWith("items."))
                return "背包物品 / 道具详情（" + ExtractSegment(id, 1) + "）";
            if (lower.StartsWith("npcs.quests."))
            {
                string q = ExtractSegment(id, 2);
                string npc = ExtractSegment(id, 3);
                string act = InferDialogAction(id, assetName);
                return string.Format("任务 [{0}] · NPC [{1}]{2}", q, npc, act);
            }
            if (lower.StartsWith("npcs.sacramentvendors."))
                return "圣城市场商贩对话（" + ExtractSegment(id, 2) + "）";
            if (lower.StartsWith("npcs."))
                return "NPC 对话 / 字幕（" + ExtractSegment(id, 1) + "）";
            if (lower.StartsWith("quests."))
                return "任务日志 / 任务目标追踪（" + ExtractSegment(id, 1) + "）";
            if (lower.StartsWith("worlds."))
                return "大地图 / 区域名与低语传送点";
            if (lower.StartsWith("activities."))
                return "悬赏任务 / 圣城建设（达诺斯） / 灾疠爆发活动";
            if (lower.StartsWith("keywords."))
                return "装备词缀 / 战斗机制关键词提示";
            if (lower.StartsWith("readablelore."))
                return "可阅读文献 / 笔记 / 卷轴";
            if (lower.StartsWith("achievement"))
                return "Steam / 游戏内成就列表";
            if (lower.StartsWith("needsreview."))
            {
                string sub = ExtractSegment(id, 1) + "." + ExtractSegment(id, 2);
                return "开发商待整理新键（likely 新系统 UI：" + sub + "）";
            }
            return "其他模块（" + ExtractSegment(id, 0) + "）";
        }

        static string InferDialogAction(string id, string assetName)
        {
            string s = (id + " " + (assetName ?? "")).ToLowerInvariant();
            if (s.Contains("eavesdrop")) return "（路过偷听台词）";
            if (s.Contains("retalk")) return "（再次交谈台词）";
            if (s.Contains("cinematic")) return "（过场动画字幕）";
            if (s.Contains("interact")) return "（主动交谈台词）";
            return "";
        }

        static string ExtractSegment(string id, int index)
        {
            if (string.IsNullOrEmpty(id)) return "?";
            var parts = id.Split('.');
            if (index >= 0 && index < parts.Length) return parts[index];
            return parts[parts.Length - 1];
        }

        static string InferSearchTips(string id, string en, List<SourceLoc> sources)
        {
            var tips = new List<string>();
            if (!string.IsNullOrEmpty(id))
            {
                string l = id.ToLowerInvariant();
                if (l.StartsWith("classes.") || l.Contains("classscreen"))
                    tips.Add("去职业创建/特质界面截图核对，并检查是否与 Insight（洞察）/ Traits（特质）同屏");
                else if (l.StartsWith("ui.common."))
                    tips.Add("通用 UI 键可能出现在多个弹窗/页签中，在 old_beta 主库搜同前缀确认前后按钮译法");
                else if (l.StartsWith("npcs."))
                    tips.Add("在 old_beta/bilingual_en_zh.tsv 搜同一 NPC 前缀看上下句语气与称呼");
                else if (l.StartsWith("items.") || l.StartsWith("enchantments.") || l.StartsWith("boons."))
                    tips.Add("对照同系列装备/符文描述格式，在游戏中打开背包/附魔面板核对是否截断或换行");
                else if (l.StartsWith("needsreview."))
                    tips.Add("在 Open Beta 游戏内触发对应界面后查看 untranslated_runtime.log 或按 F9/F10 验证位置");
            }
            if (!string.IsNullOrWhiteSpace(en) && en.Length <= 22)
                tips.Add("短词优先核对词性（名词/动词/按钮标签）与屏幕空间");
            if (sources != null && sources.Any(s => (s.Bundle ?? "").StartsWith("world_scenes_all", StringComparison.OrdinalIgnoreCase)))
                tips.Add("位于 world_scenes_all，属于特定地图区域内触发的台词/交互提示");

            return tips.Count > 0 ? string.Join("；", tips) : "结合上下文邻句与实机位置核实后，定稿写入 overrides.jsonl 并标为 resolved";
        }

        static void WriteMarkdown(string path, List<NotebookEntry> entries)
        {
            var sb = new StringBuilder();
            int openCount = entries.Count(e => e.Status == "open");
            int resolvedCount = entries.Count(e => e.Status == "resolved");

            sb.AppendLine("# Open Beta 拿不准小本本（待核查与语境排查清单）");
            sb.AppendLine();
            sb.AppendLine(string.Format("- 待核实 (`open`)：**{0}** 条 | 已敲定 (`resolved`)：**{1}** 条", openCount, resolvedCount));
            sb.AppendLine("- 用法：平时翻译或测试时遇到拿不准的词条统一记到这里；核实后将定稿写入 `overrides/overrides.jsonl`，并把 `review_notebook.jsonl` 中对应条目 `status` 改为 `resolved`。");
            sb.AppendLine();

            foreach (var statusGroup in new[] { "open", "resolved" })
            {
                var sub = entries.Where(e => e.Status == statusGroup).ToList();
                if (sub.Count == 0) continue;

                sb.AppendLine(statusGroup == "open"
                    ? string.Format("## 待核实条目 ({0})", sub.Count)
                    : string.Format("## 已敲定归档 ({0})", sub.Count));
                sb.AppendLine();

                foreach (var locGroup in sub.GroupBy(e => e.LikelyLocation, StringComparer.Ordinal))
                {
                    sb.AppendLine("### 很可能出现的位置：" + locGroup.Key);
                    sb.AppendLine();
                    foreach (var e in locGroup)
                    {
                        string box = e.Status == "resolved" ? "[x]" : "[ ]";
                        sb.AppendLine(string.Format("- {0} **`{1}`** — EN: `{2}`", box, e.Id, EscapeInline(e.En)));
                        if (!string.IsNullOrWhiteSpace(e.TentativeZhCn))
                            sb.AppendLine((e.Status == "resolved" ? "  - **定稿译法**：" : "  - **暂定译法**：") + e.TentativeZhCn);
                        sb.AppendLine(string.Format("  - **拿不准原因**：`{0}` — {1}", e.Reason, e.ReasonDetail));
                        if (!string.IsNullOrWhiteSpace(e.BundleHint))
                            sb.AppendLine("  - **资源包定位**：" + e.BundleHint);
                        if (e.Clues != null && e.Clues.Count > 0)
                            sb.AppendLine("  - **线索与候选**：" + string.Join(" | ", e.Clues));
                        sb.AppendLine("  - **排查建议**：" + e.SearchTips);
                        if (!string.IsNullOrWhiteSpace(e.Notes))
                            sb.AppendLine("  - **人工备注**：" + e.Notes);
                    }
                    sb.AppendLine();
                }
            }

            string dir = Path.GetDirectoryName(path);
            if (!string.IsNullOrEmpty(dir)) Directory.CreateDirectory(dir);
            File.WriteAllText(path, sb.ToString(), Utf8NoBom);
        }

        static void WriteTsv(string path, List<NotebookEntry> entries)
        {
            string dir = Path.GetDirectoryName(path);
            if (!string.IsNullOrEmpty(dir)) Directory.CreateDirectory(dir);
            using (var sw = new StreamWriter(path, false, Utf8Bom))
            {
                sw.WriteLine("status\tid\ten\ttentative_zh_cn\treason\treason_detail\tlikely_location\tbundle_hint\tclues\tsearch_tips\tnotes");
                foreach (var e in entries)
                {
                    sw.WriteLine(string.Join("\t", new[]
                    {
                        EscapeTsv(e.Status),
                        EscapeTsv(e.Id),
                        EscapeTsv(e.En),
                        EscapeTsv(e.TentativeZhCn),
                        EscapeTsv(e.Reason),
                        EscapeTsv(e.ReasonDetail),
                        EscapeTsv(e.LikelyLocation),
                        EscapeTsv(e.BundleHint),
                        EscapeTsv(e.Clues != null ? string.Join(" | ", e.Clues) : ""),
                        EscapeTsv(e.SearchTips),
                        EscapeTsv(e.Notes)
                    }));
                }
            }
        }

        static string EscapeInline(string s)
        {
            if (string.IsNullOrEmpty(s)) return "";
            return s.Replace("\r\n", "\\n").Replace("\n", "\\n").Replace("`", "'");
        }

        static string EscapeTsv(string s)
        {
            if (string.IsNullOrEmpty(s)) return "";
            return s.Replace("\r\n", "\\n").Replace("\n", "\\n").Replace("\r", "\\n").Replace("\t", "\\t");
        }
    }
}
