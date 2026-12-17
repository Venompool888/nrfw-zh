using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;
using Newtonsoft.Json;

namespace NrfwTools
{
    public class RawLocalizedEntry
    {
        [JsonProperty("bundle")] public string Bundle { get; set; }
        [JsonProperty("serialized_file")] public string SerializedFile { get; set; }
        [JsonProperty("path_id")] public long PathId { get; set; }
        [JsonProperty("asset_name")] public string AssetName { get; set; }
        [JsonProperty("id")] public string Id { get; set; }
        [JsonProperty("en")] public string En { get; set; }
        [JsonProperty("zh_cn")] public string ZhCn { get; set; }
        [JsonProperty("zh_tw")] public string ZhTw { get; set; }
    }

    public class SourceLoc
    {
        [JsonProperty("bundle")] public string Bundle { get; set; }
        [JsonProperty("serialized_file")] public string SerializedFile { get; set; }
        [JsonProperty("path_id")] public long PathId { get; set; }
        [JsonProperty("asset_name")] public string AssetName { get; set; }
    }

    public class CanonicalEntry
    {
        [JsonProperty("id")] public string Id { get; set; }
        [JsonProperty("asset_name")] public string AssetName { get; set; }
        [JsonProperty("category")] public string Category { get; set; }
        [JsonProperty("en")] public string En { get; set; }
        [JsonProperty("zh_cn")] public string ZhCn { get; set; }
        [JsonProperty("zh_tw")] public string ZhTw { get; set; }
        [JsonProperty("en_norm")] public string EnNorm { get; set; }
        [JsonProperty("en_hash")] public string EnHash { get; set; }
        [JsonProperty("placeholders")] public List<string> Placeholders { get; set; }
        [JsonProperty("status")] public string Status { get; set; }
        [JsonProperty("sources")] public List<SourceLoc> Sources { get; set; }
    }

    public class ConflictRecord
    {
        [JsonProperty("id")] public string Id { get; set; }
        [JsonProperty("kind")] public string Kind { get; set; }
        [JsonProperty("existing_en")] public string ExistingEn { get; set; }
        [JsonProperty("new_en")] public string NewEn { get; set; }
        [JsonProperty("existing_zh_cn")] public string ExistingZhCn { get; set; }
        [JsonProperty("new_zh_cn")] public string NewZhCn { get; set; }
        [JsonProperty("source")] public SourceLoc Source { get; set; }
    }

    public class TmByIdValue
    {
        [JsonProperty("en")] public string En { get; set; }
        [JsonProperty("zh_cn")] public string ZhCn { get; set; }
        [JsonProperty("zh_tw")] public string ZhTw { get; set; }
        [JsonProperty("category")] public string Category { get; set; }
        [JsonProperty("placeholders")] public List<string> Placeholders { get; set; }
        [JsonProperty("status")] public string Status { get; set; }
    }

    public class TmByEnExactHit
    {
        [JsonProperty("id")] public string Id { get; set; }
        [JsonProperty("zh_cn")] public string ZhCn { get; set; }
        [JsonProperty("zh_tw")] public string ZhTw { get; set; }
        [JsonProperty("category")] public string Category { get; set; }
    }

    public class TmByEnNormHit
    {
        [JsonProperty("en")] public string En { get; set; }
        [JsonProperty("zh_cn")] public string ZhCn { get; set; }
        [JsonProperty("ids")] public List<string> Ids { get; set; }
    }

    class GlossaryCandidate
    {
        public string En;
        public string ZhCn;
        public string Category;
        public string SampleId;
        public int CorpusEnHits;
        public int CoOccurHits;
    }

    class Program
    {
        static readonly UTF8Encoding Utf8NoBom = new UTF8Encoding(false);
        static readonly UTF8Encoding Utf8Bom = new UTF8Encoding(true);
        static readonly Regex PlaceholderRegex = new Regex(@"(\{\d+(?::[^}]*)?\}|<[^>]+>|\{[^{}|]+\|[^{}|]+\}|%[sdif])", RegexOptions.Compiled);
        static readonly Regex WhitespaceRegex = new Regex(@"\s+", RegexOptions.Compiled);
        static readonly Regex GlossaryIdHintRegex = new Regex(@"(?i)(^|\.)(name|title|type|classes|worlds|region|npc|boss|enemy|faction|stat|rune|effect|category|damage|attribute|comfort|status|bounty|challenge)", RegexOptions.Compiled);

        static int Main(string[] args)
        {
            string rawDir = null;
            string kbDir = null;

            for (int i = 0; i < args.Length; i++)
            {
                if (args[i] == "--raw-dir" && i + 1 < args.Length) rawDir = args[++i];
                else if (args[i] == "--kb-dir" && i + 1 < args.Length) kbDir = args[++i];
            }

            if (string.IsNullOrEmpty(rawDir) || string.IsNullOrEmpty(kbDir))
            {
                Console.Error.WriteLine("Usage: BuildKnowledgeBase.exe --raw-dir <dir> --kb-dir <dir>");
                return 1;
            }

            string rawJsonl = Path.Combine(rawDir, "localized_messages_raw.jsonl");
            if (!File.Exists(rawJsonl))
            {
                Console.Error.WriteLine("Missing input: " + rawJsonl);
                return 1;
            }

            string baselineDir = Path.Combine(kbDir, "old_beta");
            string tmDir = Path.Combine(kbDir, "tm");
            string glossaryDir = Path.Combine(kbDir, "glossary");
            Directory.CreateDirectory(baselineDir);
            Directory.CreateDirectory(tmDir);
            Directory.CreateDirectory(glossaryDir);

            var canonicalMap = new Dictionary<string, CanonicalEntry>(StringComparer.Ordinal);
            var orderedEntries = new List<CanonicalEntry>();
            var conflicts = new List<ConflictRecord>();
            int rawCount = 0;

            using (var sr = new StreamReader(rawJsonl, Utf8NoBom))
            {
                string line;
                while ((line = sr.ReadLine()) != null)
                {
                    if (string.IsNullOrWhiteSpace(line)) continue;
                    rawCount++;
                    var raw = JsonConvert.DeserializeObject<RawLocalizedEntry>(line);
                    string en = raw.En ?? "";
                    string zhCn = raw.ZhCn ?? "";
                    string zhTw = raw.ZhTw ?? "";
                    string enNorm = NormalizeEn(en);
                    string enHash = ShortHash8(en);

                    string key = !string.IsNullOrWhiteSpace(raw.Id)
                        ? raw.Id.Trim()
                        : string.Format("__noid__:{0}:{1}", raw.AssetName ?? "", enHash);

                    var src = new SourceLoc
                    {
                        Bundle = raw.Bundle,
                        SerializedFile = raw.SerializedFile,
                        PathId = raw.PathId,
                        AssetName = raw.AssetName
                    };

                    CanonicalEntry existing;
                    if (!canonicalMap.TryGetValue(key, out existing))
                    {
                        string status = ComputeStatus(en, zhCn);
                        var entry = new CanonicalEntry
                        {
                            Id = key,
                            AssetName = raw.AssetName ?? "",
                            Category = DeriveCategory(key),
                            En = en,
                            ZhCn = zhCn,
                            ZhTw = zhTw,
                            EnNorm = enNorm,
                            EnHash = enHash,
                            Placeholders = ExtractPlaceholders(en),
                            Status = status,
                            Sources = new List<SourceLoc> { src }
                        };
                        canonicalMap[key] = entry;
                        orderedEntries.Add(entry);
                    }
                    else
                    {
                        existing.Sources.Add(src);
                        if (existing.En != en || existing.ZhCn != zhCn)
                        {
                            // Prefer non-empty translation if existing was empty and EN matches
                            if (existing.En == en && string.IsNullOrWhiteSpace(existing.ZhCn) && !string.IsNullOrWhiteSpace(zhCn))
                            {
                                existing.ZhCn = zhCn;
                                existing.ZhTw = zhTw;
                                existing.Status = ComputeStatus(existing.En, existing.ZhCn);
                            }
                            else if (!(existing.En == en && string.IsNullOrWhiteSpace(zhCn)))
                            {
                                conflicts.Add(new ConflictRecord
                                {
                                    Id = key,
                                    Kind = existing.En != en ? "en_mismatch" : "zh_cn_mismatch",
                                    ExistingEn = existing.En,
                                    NewEn = en,
                                    ExistingZhCn = existing.ZhCn,
                                    NewZhCn = zhCn,
                                    Source = src
                                });
                            }
                        }
                    }
                }
            }

            // Sort canonical entries cleanly by category then id
            orderedEntries = orderedEntries
                .OrderBy(e => e.Category, StringComparer.Ordinal)
                .ThenBy(e => e.Id, StringComparer.Ordinal)
                .ToList();

            // Write kb/baseline/localized_messages.jsonl
            string canonicalPath = Path.Combine(baselineDir, "localized_messages.jsonl");
            using (var sw = new StreamWriter(canonicalPath, false, Utf8NoBom))
            {
                foreach (var e in orderedEntries)
                    sw.WriteLine(JsonConvert.SerializeObject(e));
            }

            // Write kb/baseline/bilingual_en_zh.tsv (UTF-8 with BOM)
            string tsvPath = Path.Combine(baselineDir, "bilingual_en_zh.tsv");
            using (var sw = new StreamWriter(tsvPath, false, Utf8Bom))
            {
                sw.WriteLine("id\tcategory\tasset_name\tstatus\ten\tzh_cn\tzh_tw");
                foreach (var e in orderedEntries)
                {
                    sw.WriteLine(string.Join("\t", new[]
                    {
                        EscapeTsv(e.Id),
                        EscapeTsv(e.Category),
                        EscapeTsv(e.AssetName),
                        EscapeTsv(e.Status),
                        EscapeTsv(e.En),
                        EscapeTsv(e.ZhCn),
                        EscapeTsv(e.ZhTw)
                    }));
                }
            }

            // Write kb/baseline/conflicts_and_gaps.json
            var untranslated = orderedEntries
                .Where(e => e.Status == "untranslated_in_baseline")
                .Select(e => new { id = e.Id, category = e.Category, asset_name = e.AssetName, en = e.En })
                .ToList();

            var gapsObj = new
            {
                raw_entry_count = rawCount,
                canonical_entry_count = orderedEntries.Count,
                translated_count = orderedEntries.Count(e => e.Status == "translated"),
                untranslated_in_baseline_count = untranslated.Count,
                empty_count = orderedEntries.Count(e => e.Status == "empty"),
                duplicate_conflict_count = conflicts.Count,
                conflicts = conflicts,
                untranslated_sample = untranslated.Take(200).ToList()
            };
            File.WriteAllText(
                Path.Combine(baselineDir, "conflicts_and_gaps.json"),
                JsonConvert.SerializeObject(gapsObj, Formatting.Indented),
                Utf8NoBom);

            // Build TM indices
            var tmById = new Dictionary<string, TmByIdValue>(StringComparer.Ordinal);
            var tmByEnExact = new Dictionary<string, List<TmByEnExactHit>>(StringComparer.Ordinal);
            var tmByEnNormTemp = new Dictionary<string, Dictionary<string, TmByEnNormHit>>(StringComparer.Ordinal);

            foreach (var e in orderedEntries)
            {
                tmById[e.Id] = new TmByIdValue
                {
                    En = e.En,
                    ZhCn = e.ZhCn,
                    ZhTw = e.ZhTw,
                    Category = e.Category,
                    Placeholders = e.Placeholders,
                    Status = e.Status
                };

                if (e.Status == "translated" && !string.IsNullOrWhiteSpace(e.En) && !string.IsNullOrWhiteSpace(e.ZhCn))
                {
                    List<TmByEnExactHit> exactList;
                    if (!tmByEnExact.TryGetValue(e.En, out exactList))
                    {
                        exactList = new List<TmByEnExactHit>();
                        tmByEnExact[e.En] = exactList;
                    }
                    exactList.Add(new TmByEnExactHit
                    {
                        Id = e.Id,
                        ZhCn = e.ZhCn,
                        ZhTw = e.ZhTw,
                        Category = e.Category
                    });

                    if (!string.IsNullOrEmpty(e.EnNorm))
                    {
                        Dictionary<string, TmByEnNormHit> normGroup;
                        if (!tmByEnNormTemp.TryGetValue(e.EnNorm, out normGroup))
                        {
                            normGroup = new Dictionary<string, TmByEnNormHit>(StringComparer.Ordinal);
                            tmByEnNormTemp[e.EnNorm] = normGroup;
                        }
                        string pairKey = e.En + "\u0001" + e.ZhCn;
                        TmByEnNormHit normHit;
                        if (!normGroup.TryGetValue(pairKey, out normHit))
                        {
                            normHit = new TmByEnNormHit { En = e.En, ZhCn = e.ZhCn, Ids = new List<string>() };
                            normGroup[pairKey] = normHit;
                        }
                        normHit.Ids.Add(e.Id);
                    }
                }
            }

            var tmByEnNorm = tmByEnNormTemp.ToDictionary(
                kv => kv.Key,
                kv => kv.Value.Values.ToList(),
                StringComparer.Ordinal);

            File.WriteAllText(Path.Combine(tmDir, "tm_by_id.json"), JsonConvert.SerializeObject(tmById, Formatting.Indented), Utf8NoBom);
            File.WriteAllText(Path.Combine(tmDir, "tm_by_en_exact.json"), JsonConvert.SerializeObject(tmByEnExact, Formatting.Indented), Utf8NoBom);
            File.WriteAllText(Path.Combine(tmDir, "tm_by_en_norm.json"), JsonConvert.SerializeObject(tmByEnNorm, Formatting.Indented), Utf8NoBom);

            // Mine glossary candidates
            MineGlossaryCandidates(orderedEntries, Path.Combine(glossaryDir, "glossary_candidates.tsv"));

            Console.WriteLine(string.Format(
                "KB built: raw={0}, canonical={1}, translated={2}, untranslated={3}, empty={4}, conflicts={5}",
                rawCount,
                orderedEntries.Count,
                orderedEntries.Count(e => e.Status == "translated"),
                untranslated.Count,
                orderedEntries.Count(e => e.Status == "empty"),
                conflicts.Count));

            return 0;
        }

        static void MineGlossaryCandidates(List<CanonicalEntry> entries, string outTsvPath)
        {
            var candidates = new Dictionary<string, GlossaryCandidate>(StringComparer.OrdinalIgnoreCase);

            foreach (var e in entries)
            {
                if (e.Status != "translated") continue;
                string en = (e.En ?? "").Trim();
                string zh = (e.ZhCn ?? "").Trim();
                if (en.Length < 2 || en.Length > 40 || zh.Length < 1 || zh.Length > 30) continue;
                if (en.Contains("{") || en.Contains("<") || en.Contains("\n")) continue;
                if (en.EndsWith(".") || en.EndsWith("!") || en.EndsWith("?")) continue;

                int words = en.Split(new[] { ' ' }, StringSplitOptions.RemoveEmptyEntries).Length;
                bool idHint = GlossaryIdHintRegex.IsMatch(e.Id);
                if (words > 4 && !idHint) continue;
                if (words > 6) continue;

                string key = en.ToLowerInvariant() + "\u0001" + zh;
                if (!candidates.ContainsKey(key))
                {
                    candidates[key] = new GlossaryCandidate
                    {
                        En = en,
                        ZhCn = zh,
                        Category = e.Category,
                        SampleId = e.Id
                    };
                }
            }

            // Count corpus occurrence and co-occurrence on translated entries (fast substring + boundary check)
            var translated = entries.Where(e => e.Status == "translated" && !string.IsNullOrEmpty(e.En)).ToList();
            foreach (var c in candidates.Values)
            {
                string pattern = @"\b" + Regex.Escape(c.En) + @"\b";
                var rx = new Regex(pattern, RegexOptions.IgnoreCase | RegexOptions.Compiled);
                foreach (var e in translated)
                {
                    if (rx.IsMatch(e.En))
                    {
                        c.CorpusEnHits++;
                        if ((e.ZhCn ?? "").Contains(c.ZhCn))
                            c.CoOccurHits++;
                    }
                }
            }

            var ranked = candidates.Values
                .Where(c => c.CorpusEnHits >= 2 || GlossaryIdHintRegex.IsMatch(c.SampleId))
                .OrderByDescending(c => c.CoOccurHits)
                .ThenByDescending(c => c.CorpusEnHits)
                .ThenBy(c => c.En, StringComparer.OrdinalIgnoreCase)
                .ToList();

            using (var sw = new StreamWriter(outTsvPath, false, Utf8Bom))
            {
                sw.WriteLine("en\tzh_cn\tcategory\tsample_id\tcorpus_en_hits\tcooccur_hits\tconsistency_ratio");
                foreach (var c in ranked)
                {
                    double ratio = c.CorpusEnHits > 0 ? (double)c.CoOccurHits / c.CorpusEnHits : 0.0;
                    sw.WriteLine(string.Join("\t", new[]
                    {
                        EscapeTsv(c.En),
                        EscapeTsv(c.ZhCn),
                        EscapeTsv(c.Category),
                        EscapeTsv(c.SampleId),
                        c.CorpusEnHits.ToString(),
                        c.CoOccurHits.ToString(),
                        ratio.ToString("0.00")
                    }));
                }
            }
        }

        static string ComputeStatus(string en, string zhCn)
        {
            if (string.IsNullOrWhiteSpace(en)) return "empty";
            if (string.IsNullOrWhiteSpace(zhCn)) return "untranslated_in_baseline";
            return "translated";
        }

        static string DeriveCategory(string id)
        {
            if (string.IsNullOrEmpty(id) || id.StartsWith("__noid__:")) return "uncategorized";
            var parts = id.Split('.');
            if (parts.Length >= 2) return parts[0] + "." + parts[1];
            return parts[0];
        }

        static string NormalizeEn(string s)
        {
            if (string.IsNullOrEmpty(s)) return "";
            string noTags = Regex.Replace(s, @"<[^>]+>", "");
            string norm = WhitespaceRegex.Replace(noTags.Trim(), " ").ToLowerInvariant();
            return norm;
        }

        static string ShortHash8(string s)
        {
            using (var sha = SHA256.Create())
            {
                byte[] bytes = sha.ComputeHash(Encoding.UTF8.GetBytes(s ?? ""));
                var sb = new StringBuilder(8);
                for (int i = 0; i < 4; i++) sb.Append(bytes[i].ToString("x2"));
                return sb.ToString();
            }
        }

        static List<string> ExtractPlaceholders(string s)
        {
            var list = new List<string>();
            if (string.IsNullOrEmpty(s)) return list;
            foreach (Match m in PlaceholderRegex.Matches(s))
            {
                if (!list.Contains(m.Value)) list.Add(m.Value);
            }
            return list;
        }

        static string EscapeTsv(string s)
        {
            if (string.IsNullOrEmpty(s)) return "";
            return s.Replace("\r\n", "\\n").Replace("\n", "\\n").Replace("\r", "\\n").Replace("\t", "\\t");
        }
    }
}
