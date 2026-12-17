using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text;
using Newtonsoft.Json;

namespace NrfwTools
{
    public class GlossaryMatch
    {
        [JsonProperty("en")] public string En { get; set; }
        [JsonProperty("zh_cn")] public string ZhCn { get; set; }
        [JsonProperty("domain")] public string Domain { get; set; }
        [JsonProperty("notes")] public string Notes { get; set; }
    }

    public class FuzzyHit
    {
        [JsonProperty("id")] public string Id { get; set; }
        [JsonProperty("en")] public string En { get; set; }
        [JsonProperty("zh_cn")] public string ZhCn { get; set; }
        [JsonProperty("score")] public double Score { get; set; }
    }

    public class ToTranslateEntry
    {
        [JsonProperty("id")] public string Id { get; set; }
        [JsonProperty("category")] public string Category { get; set; }
        [JsonProperty("asset_name")] public string AssetName { get; set; }
        [JsonProperty("tier")] public string Tier { get; set; }
        [JsonProperty("flag")] public string Flag { get; set; }
        [JsonProperty("en")] public string En { get; set; }
        [JsonProperty("old_en")] public string OldEn { get; set; }
        [JsonProperty("old_zh_cn")] public string OldZhCn { get; set; }
        [JsonProperty("zh_cn")] public string ZhCn { get; set; }
        [JsonProperty("placeholders")] public List<string> Placeholders { get; set; }
        [JsonProperty("candidates")] public List<FuzzyHit> Candidates { get; set; }
        [JsonProperty("matched_glossary")] public List<GlossaryMatch> MatchedGlossary { get; set; }
    }

    public class CanonicalEntry
    {
        [JsonProperty("id")] public string Id { get; set; }
        [JsonProperty("category")] public string Category { get; set; }
        [JsonProperty("en")] public string En { get; set; }
        [JsonProperty("zh_cn")] public string ZhCn { get; set; }
        [JsonProperty("status")] public string Status { get; set; }
    }

    public class ContextNeighbor
    {
        [JsonProperty("id")] public string Id { get; set; }
        [JsonProperty("en")] public string En { get; set; }
        [JsonProperty("zh_cn")] public string ZhCn { get; set; }
    }

    public class BatchItem
    {
        [JsonProperty("id")] public string Id { get; set; }
        [JsonProperty("tier")] public string Tier { get; set; }
        [JsonProperty("flag")] public string Flag { get; set; }
        [JsonProperty("en")] public string En { get; set; }
        [JsonProperty("old_en")] public string OldEn { get; set; }
        [JsonProperty("old_zh_cn")] public string OldZhCn { get; set; }
        [JsonProperty("placeholders")] public List<string> Placeholders { get; set; }
        [JsonProperty("candidates")] public List<FuzzyHit> Candidates { get; set; }
    }

    class Program
    {
        static readonly UTF8Encoding Utf8NoBom = new UTF8Encoding(false);

        static int Main(string[] args)
        {
            string toTranslatePath = null;
            string oldBetaPath = null;
            string outDir = null;
            int batchSize = 40;

            for (int i = 0; i < args.Length; i++)
            {
                if (args[i] == "--to-translate" && i + 1 < args.Length) toTranslatePath = args[++i];
                else if (args[i] == "--old-beta" && i + 1 < args.Length) oldBetaPath = args[++i];
                else if (args[i] == "--out-dir" && i + 1 < args.Length) outDir = args[++i];
                else if (args[i] == "--batch-size" && i + 1 < args.Length) int.TryParse(args[++i], out batchSize);
            }

            if (string.IsNullOrEmpty(toTranslatePath) || string.IsNullOrEmpty(oldBetaPath) || string.IsNullOrEmpty(outDir))
            {
                Console.Error.WriteLine("Usage: ExportBatches.exe --to-translate <to_translate.jsonl> --old-beta <kb\\old_beta\\localized_messages.jsonl> --out-dir <work\\batches> [--batch-size 40]");
                return 1;
            }

            if (batchSize < 1) batchSize = 40;
            Directory.CreateDirectory(outDir);

            // Clean previous batch_*.json files so stale batches from prior runs don't linger
            foreach (var oldFile in Directory.GetFiles(outDir, "batch_*.json"))
            {
                File.Delete(oldFile);
            }

            var toTranslate = new List<ToTranslateEntry>();
            if (File.Exists(toTranslatePath))
            {
                using (var sr = new StreamReader(toTranslatePath, Utf8NoBom))
                {
                    string line;
                    while ((line = sr.ReadLine()) != null)
                    {
                        if (string.IsNullOrWhiteSpace(line)) continue;
                        var item = JsonConvert.DeserializeObject<ToTranslateEntry>(line);
                        if (item != null) toTranslate.Add(item);
                    }
                }
            }

            // Load 旧公测 canonical entries grouped by category for context neighbors
            var neighborsByCategory = new Dictionary<string, List<ContextNeighbor>>(StringComparer.Ordinal);
            if (File.Exists(oldBetaPath))
            {
                using (var sr = new StreamReader(oldBetaPath, Utf8NoBom))
                {
                    string line;
                    while ((line = sr.ReadLine()) != null)
                    {
                        if (string.IsNullOrWhiteSpace(line)) continue;
                        var e = JsonConvert.DeserializeObject<CanonicalEntry>(line);
                        if (e == null || e.Status != "translated" || string.IsNullOrWhiteSpace(e.ZhCn)) continue;
                        string cat = e.Category ?? "uncategorized";
                        List<ContextNeighbor> list;
                        if (!neighborsByCategory.TryGetValue(cat, out list))
                        {
                            list = new List<ContextNeighbor>();
                            neighborsByCategory[cat] = list;
                        }
                        list.Add(new ContextNeighbor { Id = e.Id, En = e.En, ZhCn = e.ZhCn });
                    }
                }
            }

            var grouped = toTranslate
                .GroupBy(t => string.IsNullOrEmpty(t.Category) ? "uncategorized" : t.Category, StringComparer.Ordinal)
                .Select(g => new { Priority = GetPriority(g.Key), Group = g })
                .OrderBy(x => x.Priority, StringComparer.Ordinal)
                .ThenBy(x => x.Group.Key, StringComparer.Ordinal)
                .ToList();

            var indexMd = new StringBuilder();
            indexMd.AppendLine("# Open Beta 上下文分组翻译批次索引");
            indexMd.AppendLine();
            indexMd.AppendLine(string.Format("- 待译总条目：**{0}**", toTranslate.Count));
            indexMd.AppendLine(string.Format("- 分类数：**{0}**，单批上限：**{1}**", grouped.Count, batchSize));
            indexMd.AppendLine("- 分阶段优先级：`P1_UI_SYSTEM`（菜单/系统）→ `P2_GEAR_SKILLS`（装备/技能/世界）→ `P3_QUEST_DIALOG`（任务/剧情对话）→ `P4_LORE_OTHER`（文献/其他）");
            indexMd.AppendLine("- 翻译提示词模板见：`PROMPT_TEMPLATE.md`");
            indexMd.AppendLine();
            indexMd.AppendLine("| 批次文件 | 优先级 | 分类 (`category`) | 条目数 | 命中词汇数 | 上下文参考句数 |");
            indexMd.AppendLine("| --- | --- | --- | --- | --- | --- |");

            int batchNum = 0;
            foreach (var entry in grouped)
            {
                string priority = entry.Priority;
                var grp = entry.Group;
                string cat = grp.Key;
                var sortedItems = grp.OrderBy(x => x.Id, StringComparer.Ordinal).ToList();

                for (int offset = 0; offset < sortedItems.Count; offset += batchSize)
                {
                    batchNum++;
                    var slice = sortedItems.Skip(offset).Take(batchSize).ToList();
                    string safeCat = SanitizeName(cat);
                    string fileName = string.Format("batch_{0:000}_{1}_{2}.json", batchNum, priority.Substring(0, 2), safeCat);

                    // Pick up to 5 context neighbors sharing the closest ID prefix (first 3 dot segments if possible)
                    var contextNeighbors = PickContextNeighbors(cat, slice, neighborsByCategory);

                    var glossaryMap = new Dictionary<string, GlossaryMatch>(StringComparer.OrdinalIgnoreCase);
                    foreach (var it in slice)
                    {
                        if (it.MatchedGlossary == null) continue;
                        foreach (var g in it.MatchedGlossary)
                        {
                            if (!glossaryMap.ContainsKey(g.En)) glossaryMap[g.En] = g;
                        }
                    }

                    var batchObj = new
                    {
                        batch_id = batchNum,
                        priority = priority,
                        category = cat,
                        item_count = slice.Count,
                        context_neighbors = contextNeighbors,
                        glossary_in_batch = glossaryMap.Values.OrderBy(g => g.En, StringComparer.OrdinalIgnoreCase).ToList(),
                        items = slice.Select(it => new BatchItem
                        {
                            Id = it.Id,
                            Tier = it.Tier,
                            Flag = it.Flag,
                            En = it.En,
                            OldEn = it.OldEn ?? "",
                            OldZhCn = it.OldZhCn ?? "",
                            Placeholders = it.Placeholders ?? new List<string>(),
                            Candidates = it.Candidates ?? new List<FuzzyHit>()
                        }).ToList()
                    };

                    File.WriteAllText(
                        Path.Combine(outDir, fileName),
                        JsonConvert.SerializeObject(batchObj, Formatting.Indented),
                        Utf8NoBom);

                    indexMd.AppendLine(string.Format("| `{0}` | `{1}` | `{2}` | {3} | {4} | {5} |",
                        fileName, priority, cat, slice.Count, glossaryMap.Count, contextNeighbors.Count));
                }
            }

            File.WriteAllText(Path.Combine(outDir, "batch_index.md"), indexMd.ToString(), Utf8NoBom);
            WritePromptTemplate(Path.Combine(outDir, "PROMPT_TEMPLATE.md"));

            Console.WriteLine(string.Format("Exported {0} batch(es) covering {1} entries to {2}",
                batchNum, toTranslate.Count, outDir));
            return 0;
        }

        static string GetPriority(string category)
        {
            if (string.IsNullOrEmpty(category)) return "P4_LORE_OTHER";
            string top = category.Split('.')[0];
            if (top == "ui" || top == "settings" || top == "classes" || top == "keywords")
                return "P1_UI_SYSTEM";
            if (top == "items" || top == "enchantments" || top == "boons" || top == "activities" || top == "worlds")
                return "P2_GEAR_SKILLS";
            if (top == "NPCs" || top == "quests" || top == "cinematics" || top == "entities")
                return "P3_QUEST_DIALOG";
            return "P4_LORE_OTHER";
        }

        static List<ContextNeighbor> PickContextNeighbors(
            string category,
            List<ToTranslateEntry> slice,
            Dictionary<string, List<ContextNeighbor>> neighborsByCategory)
        {
            List<ContextNeighbor> pool;
            if (!neighborsByCategory.TryGetValue(category, out pool) || pool.Count == 0)
                return new List<ContextNeighbor>();

            // Prefer neighbors sharing the first 3 segments of the first item's ID (same quest/NPC)
            string prefix3 = "";
            if (slice.Count > 0 && !string.IsNullOrEmpty(slice[0].Id))
            {
                var parts = slice[0].Id.Split('.');
                if (parts.Length >= 3) prefix3 = parts[0] + "." + parts[1] + "." + parts[2] + ".";
            }

            var preferred = string.IsNullOrEmpty(prefix3)
                ? new List<ContextNeighbor>()
                : pool.Where(n => n.Id.StartsWith(prefix3, StringComparison.Ordinal)).Take(5).ToList();

            if (preferred.Count >= 5) return preferred;

            var result = new List<ContextNeighbor>(preferred);
            var used = new HashSet<string>(result.Select(r => r.Id), StringComparer.Ordinal);
            foreach (var n in pool)
            {
                if (result.Count >= 5) break;
                if (used.Add(n.Id)) result.Add(n);
            }
            return result;
        }

        static string SanitizeName(string s)
        {
            var sb = new StringBuilder(s.Length);
            foreach (char c in s)
            {
                if (char.IsLetterOrDigit(c) || c == '_' || c == '-') sb.Append(c);
                else sb.Append('_');
            }
            string res = sb.ToString().Trim('_');
            if (res.Length > 40) res = res.Substring(0, 40);
            return string.IsNullOrEmpty(res) ? "misc" : res;
        }

        static void WritePromptTemplate(string path)
        {
            var sb = new StringBuilder();
            sb.AppendLine("# Open Beta 批次翻译提示词模板");
            sb.AppendLine();
            sb.AppendLine("将单个 `batch_XXX_*.json` 与 `kb/glossary/style_guide.md` 一起作为上下文提供给译者或 AI，并要求严格输出 JSONL（每行一条）：");
            sb.AppendLine();
            sb.AppendLine("```text");
            sb.AppendLine("你是《恶意不息》(No Rest for the Wicked) 的专业本地化译者。");
            sb.AppendLine("请严格遵守 kb/glossary/style_guide.md 中的风格与标签规范，以及下方 batch JSON 中的：");
            sb.AppendLine("1. glossary_in_batch：必须优先使用表中给出的官方固定简中译名（如 Cerim=塞利姆、Pestilence=灾疠）。");
            sb.AppendLine("2. context_neighbors：参考旧公测同一 NPC/任务的语气、人称与译法，保持对话连贯。");
            sb.AppendLine("3. items[].old_en / old_zh_cn：若存在旧译文，仅针对英文改动处做最小必要修改。");
            sb.AppendLine("4. items[].placeholders：原文中的所有占位符（{0}、<%g ... %>、<color=...>、[!s...] 等）必须 100% 保留。");
            sb.AppendLine("5. 拿不准小本本机制：若某条因语境不足/多义词而拿不准，仍请给出最佳暂定译文，同时在该行追加 \"uncertain\":true 与 \"uncertain_reason\":\"<原因>\"，系统会自动收入小本本并推断实机位置供集中排查。");
            sb.AppendLine();
            sb.AppendLine("请仅输出合法的 JSONL（不要 Markdown 代码围栏，每行一条对应一个 item）：");
            sb.AppendLine("{\"id\":\"<原id>\",\"en\":\"<原en>\",\"zh_cn\":\"<简中译文>\"}");
            sb.AppendLine("（若拿不准则输出：{\"id\":\"<原id>\",\"en\":\"<原en>\",\"zh_cn\":\"<暂定译文>\",\"uncertain\":true,\"uncertain_reason\":\"<原因>\"})");
            sb.AppendLine("```");
            File.WriteAllText(path, sb.ToString(), Utf8NoBom);
        }
    }
}
