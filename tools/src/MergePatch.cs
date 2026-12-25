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
    public class PatchInputRow
    {
        [JsonProperty("id")] public string Id { get; set; }
        [JsonProperty("en")] public string En { get; set; }
        [JsonProperty("ref_en", NullValueHandling = NullValueHandling.Ignore)] public string RefEn { get; set; }
        [JsonProperty("zh_cn")] public string ZhCn { get; set; }
        [JsonProperty("zh_tw")] public string ZhTw { get; set; }
        [JsonProperty("tier")] public string Tier { get; set; }
    }

    public class RawExtractRow
    {
        [JsonProperty("asset_name")] public string AssetName { get; set; }
        [JsonProperty("id")] public string Id { get; set; }
        [JsonProperty("en")] public string En { get; set; }
        [JsonProperty("zh_cn")] public string ZhCn { get; set; }
        [JsonProperty("zh_tw")] public string ZhTw { get; set; }
    }

    public class ToTranslateRow
    {
        [JsonProperty("id")] public string Id { get; set; }
        [JsonProperty("flag")] public string Flag { get; set; }
        [JsonProperty("en")] public string En { get; set; }
    }

    public class TmByEnExactHit
    {
        [JsonProperty("id")] public string Id { get; set; }
        [JsonProperty("zh_cn")] public string ZhCn { get; set; }
    }

    public class MergedPatchRow
    {
        [JsonProperty("id")] public string Id { get; set; }
        [JsonProperty("en")] public string En { get; set; }
        [JsonProperty("ref_en", NullValueHandling = NullValueHandling.Ignore)] public string RefEn { get; set; }
        [JsonProperty("zh_cn")] public string ZhCn { get; set; }
        [JsonProperty("source_tier")] public string SourceTier { get; set; }
    }

    public class MergedPatchTwRow
    {
        [JsonProperty("id")] public string Id { get; set; }
        [JsonProperty("en")] public string En { get; set; }
        [JsonProperty("ref_en", NullValueHandling = NullValueHandling.Ignore)] public string RefEn { get; set; }
        [JsonProperty("zh_tw")] public string ZhTw { get; set; }
        [JsonProperty("source_tier")] public string SourceTier { get; set; }
    }

    public class StaleRejectedRow
    {
        [JsonProperty("id")] public string Id { get; set; }
        [JsonProperty("layer")] public string Layer { get; set; }
        [JsonProperty("reason")] public string Reason { get; set; }
        [JsonProperty("stale_en")] public string StaleEn { get; set; }
        [JsonProperty("current_en")] public string CurrentEn { get; set; }
        [JsonProperty("stale_zh_cn", NullValueHandling = NullValueHandling.Ignore)] public string StaleZhCn { get; set; }
        [JsonProperty("stale_zh_tw", NullValueHandling = NullValueHandling.Ignore)] public string StaleZhTw { get; set; }
    }

    public class LocalizedTextAssetInput
    {
        [JsonProperty("asset_name")] public string AssetName { get; set; }
        [JsonProperty("en")] public string En { get; set; }
        [JsonProperty("zh_cn")] public string ZhCn { get; set; }
        [JsonProperty("zh_tw")] public string ZhTw { get; set; }
    }

    public class RuntimePatchTwSection
    {
        [JsonProperty("by_id_count")] public int ByIdCount { get; set; }
        [JsonProperty("text_asset_count")] public int TextAssetCount { get; set; }
        [JsonProperty("by_id")] public Dictionary<string, string> ById { get; set; }
        [JsonProperty("text_assets")] public Dictionary<string, string> TextAssets { get; set; }
    }

    public class RuntimePatchOutput
    {
        [JsonProperty("schema_version")] public int SchemaVersion { get; set; }
        [JsonProperty("patch_version", NullValueHandling = NullValueHandling.Ignore)] public string PatchVersion { get; set; }
        [JsonProperty("patch_mode")] public string PatchMode { get; set; }
        [JsonProperty("generated_at_utc")] public string GeneratedAtUtc { get; set; }
        [JsonProperty("entry_count")] public int EntryCount { get; set; }
        [JsonProperty("by_id_count")] public int ByIdCount { get; set; }
        [JsonProperty("by_en_count")] public int ByEnCount { get; set; }
        [JsonProperty("untranslated_id_count")] public int UntranslatedIdCount { get; set; }
        [JsonProperty("skipped_ambiguous_en_count")] public int SkippedAmbiguousEnCount { get; set; }
        [JsonProperty("stale_rejected_count")] public int StaleRejectedCount { get; set; }
        [JsonProperty("text_asset_count")] public int TextAssetCount { get; set; }
        [JsonProperty("by_id")] public Dictionary<string, string> ById { get; set; }
        [JsonProperty("by_en")] public Dictionary<string, string> ByEn { get; set; }
        [JsonProperty("untranslated_ids")] public List<string> UntranslatedIds { get; set; }
        [JsonProperty("text_assets")] public Dictionary<string, string> TextAssets { get; set; }
        [JsonProperty("zh_tw", NullValueHandling = NullValueHandling.Ignore)] public RuntimePatchTwSection ZhTw { get; set; }
    }

    class Program
    {
        static readonly UTF8Encoding Utf8NoBom = new UTF8Encoding(false);
        static readonly Regex StripMarkupForEnCheckRegex = new Regex(@"(<[^>]+>|\[[^\]]+\]|\{\d+(?::[^}]*)?\})", RegexOptions.Compiled);
        static readonly Regex AlphaWordRegex = new Regex(@"[A-Za-z]{2,}", RegexOptions.Compiled);
        static readonly Regex RomanNumeralRegex = new Regex(@"^[IVXLCDM]+$", RegexOptions.IgnoreCase | RegexOptions.Compiled);

        static int Main(string[] args)
        {
            string autoPath = null;
            string translatedPath = null;
            string overridesPath = null;
            string overridesTwPath = null;
            var hiddenBackfillPaths = new List<string>();
            string targetRawPath = null;
            string tmEnPath = null;
            string toTranslatePath = null;
            string oldTextAssetsPath = null;
            string targetTextAssetsPath = null;
            string outJsonl = null;
            string outJsonlTw = null;
            string outRuntime = null;
            string outStale = null;
            string patchVersion = null;
            bool deltaOnly = false;

            for (int i = 0; i < args.Length; i++)
            {
                if (args[i] == "--auto" && i + 1 < args.Length) autoPath = args[++i];
                else if (args[i] == "--translated" && i + 1 < args.Length) translatedPath = args[++i];
                else if (args[i] == "--overrides" && i + 1 < args.Length) overridesPath = args[++i];
                else if (args[i] == "--overrides-tw" && i + 1 < args.Length) overridesTwPath = args[++i];
                else if (args[i] == "--hidden-backfill" && i + 1 < args.Length) hiddenBackfillPaths.Add(args[++i]);
                else if (args[i] == "--target-raw" && i + 1 < args.Length) targetRawPath = args[++i];
                else if (args[i] == "--tm-en" && i + 1 < args.Length) tmEnPath = args[++i];
                else if (args[i] == "--to-translate" && i + 1 < args.Length) toTranslatePath = args[++i];
                else if ((args[i] == "--old-text-assets" || args[i] == "--text-assets") && i + 1 < args.Length) oldTextAssetsPath = args[++i];
                else if (args[i] == "--target-text-assets" && i + 1 < args.Length) targetTextAssetsPath = args[++i];
                else if (args[i] == "--out-jsonl" && i + 1 < args.Length) outJsonl = args[++i];
                else if (args[i] == "--out-jsonl-tw" && i + 1 < args.Length) outJsonlTw = args[++i];
                else if (args[i] == "--out-runtime" && i + 1 < args.Length) outRuntime = args[++i];
                else if (args[i] == "--out-stale" && i + 1 < args.Length) outStale = args[++i];
                else if (args[i] == "--patch-version" && i + 1 < args.Length) patchVersion = args[++i];
                else if (args[i] == "--delta-only") deltaOnly = true;
            }

            if (string.IsNullOrEmpty(autoPath) || string.IsNullOrEmpty(outJsonl) || string.IsNullOrEmpty(outRuntime))
            {
                Console.Error.WriteLine("Usage: MergePatch.exe --auto <auto_matched.jsonl> [--translated <file.jsonl>] [--overrides <overrides.jsonl>] [--overrides-tw <overrides_zh_tw.jsonl>] [--hidden-backfill <hidden_items_backfill.jsonl>] [--target-raw <localized_messages_raw.jsonl>] [--tm-en <tm_by_en_exact.json>] [--to-translate <to_translate.jsonl>] [--old-text-assets <json>] [--target-text-assets <json>] [--patch-version <ver>] [--delta-only] --out-jsonl <merged_patch.jsonl> [--out-jsonl-tw <merged_patch_zh_tw.jsonl>] --out-runtime <runtime_patch.json>");
                return 1;
            }

            // 1. Load current target truth map (id -> en, id -> zh_cn, id -> zh_tw) if provided
            Dictionary<string, string> targetEnById = null;
            Dictionary<string, string> targetZhById = null;
            Dictionary<string, string> targetTwById = null;
            if (!string.IsNullOrEmpty(targetRawPath) && File.Exists(targetRawPath))
            {
                targetEnById = new Dictionary<string, string>(StringComparer.Ordinal);
                targetZhById = new Dictionary<string, string>(StringComparer.Ordinal);
                targetTwById = new Dictionary<string, string>(StringComparer.Ordinal);
                LoadTargetTruth(targetRawPath, targetEnById, targetZhById, targetTwById);
            }

            var merged = new Dictionary<string, MergedPatchRow>(StringComparer.Ordinal);
            var staleRejected = new List<StaleRejectedRow>();

            // auto_matched already comes from current target diff; still verify if targetEnById exists
            LoadLayer(autoPath, "auto_matched", targetEnById, false, merged, staleRejected);
            if (!string.IsNullOrEmpty(translatedPath) && File.Exists(translatedPath))
                LoadLayer(translatedPath, "translated", targetEnById, true, merged, staleRejected);
            if (!string.IsNullOrEmpty(overridesPath) && File.Exists(overridesPath))
                LoadLayer(overridesPath, "override", targetEnById, true, merged, staleRejected);
            foreach (var hbPath in hiddenBackfillPaths)
            {
                if (!string.IsNullOrEmpty(hbPath) && File.Exists(hbPath))
                    LoadHiddenBackfillLayer(hbPath, targetEnById, targetZhById, merged, staleRejected);
            }

            var ordered = merged.Values
                .OrderBy(r => r.Id, StringComparer.Ordinal)
                .ToList();

            string jsonlDir = Path.GetDirectoryName(outJsonl);
            if (!string.IsNullOrEmpty(jsonlDir)) Directory.CreateDirectory(jsonlDir);
            using (var sw = new StreamWriter(outJsonl, false, Utf8NoBom))
            {
                foreach (var row in ordered)
                {
                    sw.WriteLine(JsonConvert.SerializeObject(row));
                }
            }

            // 2. Build globally safe by_en & explicit untranslated_ids
            var ambiguousEn = new HashSet<string>(StringComparer.Ordinal);

            if (!string.IsNullOrEmpty(tmEnPath) && File.Exists(tmEnPath))
            {
                var tmEn = JsonConvert.DeserializeObject<Dictionary<string, List<TmByEnExactHit>>>(
                    File.ReadAllText(tmEnPath, Utf8NoBom));
                if (tmEn != null)
                {
                    foreach (var kv in tmEn)
                    {
                        var distinctZh = kv.Value
                            .Where(h => !string.IsNullOrWhiteSpace(h.ZhCn))
                            .Select(h => h.ZhCn)
                            .Distinct(StringComparer.Ordinal)
                            .ToList();
                        if (distinctZh.Count > 1)
                            ambiguousEn.Add(kv.Key);
                    }
                }
            }

            var untranslatedIds = new HashSet<string>(StringComparer.Ordinal);
            if (!string.IsNullOrEmpty(toTranslatePath) && File.Exists(toTranslatePath))
            {
                using (var sr = new StreamReader(toTranslatePath, Utf8NoBom))
                {
                    string line;
                    while ((line = sr.ReadLine()) != null)
                    {
                        if (string.IsNullOrWhiteSpace(line)) continue;
                        var tt = JsonConvert.DeserializeObject<ToTranslateRow>(line);
                        if (tt == null || string.IsNullOrWhiteSpace(tt.Id)) continue;
                        if (tt.Flag == "needs_disambiguation" && !string.IsNullOrWhiteSpace(tt.En))
                            ambiguousEn.Add(tt.En);
                        if (!tt.Id.StartsWith("__noid__:", StringComparison.Ordinal) && !merged.ContainsKey(tt.Id))
                        {
                            if (!deltaOnly || IsOfficialUntranslatedForDelta(tt.En, targetZhById, tt.Id))
                                untranslatedIds.Add(tt.Id);
                        }
                    }
                }
            }

            if (targetEnById != null)
            {
                foreach (var kv in targetEnById)
                {
                    if (!string.IsNullOrWhiteSpace(kv.Value) &&
                        !kv.Key.StartsWith("__noid__:", StringComparison.Ordinal) &&
                        !merged.ContainsKey(kv.Key))
                    {
                        if (!deltaOnly || IsOfficialUntranslatedForDelta(kv.Value, targetZhById, kv.Key))
                            untranslatedIds.Add(kv.Key);
                    }
                }
            }

            var byId = new Dictionary<string, string>(StringComparer.Ordinal);
            var enCandidates = new Dictionary<string, HashSet<string>>(StringComparer.Ordinal);

            foreach (var row in ordered)
            {
                if (!string.IsNullOrWhiteSpace(row.Id) && !row.Id.StartsWith("__noid__:", StringComparison.Ordinal))
                {
                    if (deltaOnly && targetZhById != null)
                    {
                        string tgtZh;
                        if (!targetZhById.TryGetValue(row.Id, out tgtZh) || !string.Equals(tgtZh, row.ZhCn, StringComparison.Ordinal))
                            byId[row.Id] = row.ZhCn;
                    }
                    else
                    {
                        byId[row.Id] = row.ZhCn;
                    }
                }

                if (!deltaOnly && !string.IsNullOrWhiteSpace(row.En))
                {
                    HashSet<string> set;
                    if (!enCandidates.TryGetValue(row.En, out set))
                    {
                        set = new HashSet<string>(StringComparer.Ordinal);
                        enCandidates[row.En] = set;
                    }
                    set.Add(row.ZhCn);
                }
            }

            var byEn = new Dictionary<string, string>(StringComparer.Ordinal);
            int skippedAmbiguousEn = 0;
            if (!deltaOnly)
            {
                foreach (var kv in enCandidates)
                {
                    if (ambiguousEn.Contains(kv.Key) || kv.Value.Count > 1)
                    {
                        skippedAmbiguousEn++;
                        continue;
                    }
                    if (kv.Value.Count == 1)
                    {
                        byEn[kv.Key] = kv.Value.First();
                    }
                }
            }

            // 3. LocalizedTextAsset safe reuse (only if target EN matches old EN when targetTextAssetsPath is supplied)
            var textAssetsMap = BuildSafeTextAssetsMap(oldTextAssetsPath, targetTextAssetsPath, false);

            // 4. Optional Traditional Chinese (zh_tw) dual-locale merge (schema v3)
            bool hasTwOverrides = !string.IsNullOrEmpty(overridesTwPath) && File.Exists(overridesTwPath);
            Dictionary<string, string> twById = null;
            Dictionary<string, string> twTextAssetsMap = null;
            if (hasTwOverrides)
            {
                var twOverrides = LoadTwLayer(overridesTwPath, targetEnById, staleRejected);
                var twQaRows = new Dictionary<string, MergedPatchTwRow>(twOverrides, StringComparer.Ordinal);
                if (!deltaOnly && targetTwById != null)
                {
                    foreach (var kv in targetTwById)
                    {
                        if (string.IsNullOrWhiteSpace(kv.Key) ||
                            kv.Key.StartsWith("__noid__:", StringComparison.Ordinal) ||
                            string.IsNullOrWhiteSpace(kv.Value) ||
                            twQaRows.ContainsKey(kv.Key))
                        {
                            continue;
                        }
                        string curEn = "";
                        if (targetEnById != null) targetEnById.TryGetValue(kv.Key, out curEn);
                        twQaRows[kv.Key] = new MergedPatchTwRow
                        {
                            Id = kv.Key,
                            En = curEn ?? "",
                            ZhTw = kv.Value,
                            SourceTier = "auto_matched"
                        };
                    }
                }
                foreach (var hbPath in hiddenBackfillPaths)
                {
                    if (!string.IsNullOrEmpty(hbPath) && File.Exists(hbPath))
                        LoadHiddenBackfillTwLayer(hbPath, targetEnById, targetTwById, twQaRows, staleRejected);
                }

                var twOrdered = twQaRows.Values
                    .OrderBy(r => r.Id, StringComparer.Ordinal)
                    .ToList();

                if (!string.IsNullOrEmpty(outJsonlTw))
                {
                    string twJsonlDir = Path.GetDirectoryName(outJsonlTw);
                    if (!string.IsNullOrEmpty(twJsonlDir)) Directory.CreateDirectory(twJsonlDir);
                    using (var sw = new StreamWriter(outJsonlTw, false, Utf8NoBom))
                    {
                        foreach (var row in twOrdered)
                        {
                            sw.WriteLine(JsonConvert.SerializeObject(row));
                        }
                    }
                }

                twById = new Dictionary<string, string>(StringComparer.Ordinal);
                foreach (var row in twOrdered)
                {
                    if (string.IsNullOrWhiteSpace(row.Id) || row.Id.StartsWith("__noid__:", StringComparison.Ordinal))
                        continue;

                    if (deltaOnly && targetTwById != null)
                    {
                        string tgtTw;
                        if (!targetTwById.TryGetValue(row.Id, out tgtTw) || !string.Equals(tgtTw, row.ZhTw, StringComparison.Ordinal))
                            twById[row.Id] = row.ZhTw;
                    }
                    else
                    {
                        twById[row.Id] = row.ZhTw;
                    }
                }

                twTextAssetsMap = BuildSafeTextAssetsMap(oldTextAssetsPath, targetTextAssetsPath, true);
            }

            var runtimeObj = new RuntimePatchOutput
            {
                SchemaVersion = hasTwOverrides ? 3 : 2,
                PatchVersion = string.IsNullOrWhiteSpace(patchVersion) ? null : patchVersion.Trim(),
                PatchMode = deltaOnly ? "delta_only" : "full",
                GeneratedAtUtc = DateTime.UtcNow.ToString("o"),
                EntryCount = ordered.Count,
                ByIdCount = byId.Count,
                ByEnCount = byEn.Count,
                UntranslatedIdCount = untranslatedIds.Count,
                SkippedAmbiguousEnCount = skippedAmbiguousEn,
                StaleRejectedCount = staleRejected.Count,
                TextAssetCount = textAssetsMap.Count,
                ById = byId,
                ByEn = byEn,
                UntranslatedIds = untranslatedIds.OrderBy(s => s, StringComparer.Ordinal).ToList(),
                TextAssets = textAssetsMap,
                ZhTw = hasTwOverrides
                    ? new RuntimePatchTwSection
                    {
                        ByIdCount = twById.Count,
                        TextAssetCount = twTextAssetsMap.Count,
                        ById = twById,
                        TextAssets = twTextAssetsMap
                    }
                    : null
            };

            string runtimeDir = Path.GetDirectoryName(outRuntime);
            if (!string.IsNullOrEmpty(runtimeDir)) Directory.CreateDirectory(runtimeDir);
            File.WriteAllText(outRuntime, JsonConvert.SerializeObject(runtimeObj, Formatting.Indented), Utf8NoBom);

            if (string.IsNullOrEmpty(outStale) && !string.IsNullOrEmpty(runtimeDir))
                outStale = Path.Combine(runtimeDir, "stale_rejected.json");
            if (!string.IsNullOrEmpty(outStale))
            {
                File.WriteAllText(outStale, JsonConvert.SerializeObject(new
                {
                    stale_rejected_count = staleRejected.Count,
                    items = staleRejected
                }, Formatting.Indented), Utf8NoBom);
            }

            string summary = string.Format(
                "Merge complete: total={0}, by_id={1}, by_en={2} (skipped ambiguous={3}), untranslated_ids={4}, stale_rejected={5}, text_assets={6}",
                ordered.Count, byId.Count, byEn.Count, skippedAmbiguousEn, untranslatedIds.Count, staleRejected.Count, textAssetsMap.Count);
            if (hasTwOverrides)
            {
                summary += string.Format(" | zh_tw: by_id={0}, text_assets={1}", twById.Count, twTextAssetsMap.Count);
            }
            Console.WriteLine(summary);

            return 0;
        }

        static void LoadTargetTruth(
            string targetRawPath,
            Dictionary<string, string> enMap,
            Dictionary<string, string> zhMap,
            Dictionary<string, string> twMap)
        {
            using (var sr = new StreamReader(targetRawPath, Utf8NoBom))
            {
                string line;
                while ((line = sr.ReadLine()) != null)
                {
                    if (string.IsNullOrWhiteSpace(line)) continue;
                    var raw = JsonConvert.DeserializeObject<RawExtractRow>(line);
                    if (raw == null) continue;
                    string en = raw.En ?? "";
                    string zh = raw.ZhCn ?? "";
                    string tw = raw.ZhTw ?? "";
                    string key = !string.IsNullOrWhiteSpace(raw.Id)
                        ? raw.Id.Trim()
                        : string.Format("__noid__:{0}:{1}", raw.AssetName ?? "", ShortHash8(en));
                    if (!enMap.ContainsKey(key))
                    {
                        enMap[key] = en;
                        zhMap[key] = zh;
                        twMap[key] = tw;
                    }
                    else
                    {
                        string existingZh;
                        if (zhMap.TryGetValue(key, out existingZh) && string.IsNullOrWhiteSpace(existingZh) && !string.IsNullOrWhiteSpace(zh))
                            zhMap[key] = zh;
                        string existingTw;
                        if (twMap.TryGetValue(key, out existingTw) && string.IsNullOrWhiteSpace(existingTw) && !string.IsNullOrWhiteSpace(tw))
                            twMap[key] = tw;
                    }
                }
            }
        }

        static Dictionary<string, MergedPatchTwRow> LoadTwLayer(
            string path,
            Dictionary<string, string> targetEnById,
            List<StaleRejectedRow> staleRejected)
        {
            var result = new Dictionary<string, MergedPatchTwRow>(StringComparer.Ordinal);
            if (!File.Exists(path)) return result;
            using (var sr = new StreamReader(path, Utf8NoBom))
            {
                string line;
                while ((line = sr.ReadLine()) != null)
                {
                    if (string.IsNullOrWhiteSpace(line)) continue;
                    var row = JsonConvert.DeserializeObject<PatchInputRow>(line);
                    if (row == null || string.IsNullOrWhiteSpace(row.Id)) continue;
                    if (string.IsNullOrWhiteSpace(row.ZhTw)) continue;

                    string rowEn = row.En ?? "";
                    if (targetEnById != null)
                    {
                        string curEn;
                        if (!targetEnById.TryGetValue(row.Id, out curEn))
                        {
                            staleRejected.Add(new StaleRejectedRow
                            {
                                Id = row.Id,
                                Layer = "override_tw",
                                Reason = "id_not_in_target",
                                StaleEn = rowEn,
                                CurrentEn = "",
                                StaleZhTw = row.ZhTw
                            });
                            continue;
                        }
                        if (!string.Equals(curEn, rowEn, StringComparison.Ordinal))
                        {
                            staleRejected.Add(new StaleRejectedRow
                            {
                                Id = row.Id,
                                Layer = "override_tw",
                                Reason = "en_mismatch_stale",
                                StaleEn = rowEn,
                                CurrentEn = curEn,
                                StaleZhTw = row.ZhTw
                            });
                            continue;
                        }
                    }

                    result[row.Id] = new MergedPatchTwRow
                    {
                        Id = row.Id,
                        En = rowEn,
                        ZhTw = row.ZhTw,
                        SourceTier = "override_tw"
                    };
                }
            }
            return result;
        }

        static bool IsOfficialUntranslatedForDelta(string en, Dictionary<string, string> targetZhById, string id)
        {
            if (targetZhById == null) return true;
            string zh;
            if (!targetZhById.TryGetValue(id, out zh) || string.IsNullOrWhiteSpace(zh))
                return true;

            string enTrim = (en ?? "").Trim();
            string zhTrim = zh.Trim();
            if (string.Equals(enTrim, zhTrim, StringComparison.Ordinal))
            {
                string strippedEn = StripMarkupForEnCheckRegex.Replace(enTrim, "").Trim();
                if (AlphaWordRegex.IsMatch(strippedEn) && !RomanNumeralRegex.IsMatch(strippedEn))
                    return true;
            }
            return false;
        }

        static void LoadLayer(
            string path,
            string defaultLayerName,
            Dictionary<string, string> targetEnById,
            bool forceDefaultTier,
            Dictionary<string, MergedPatchRow> target,
            List<StaleRejectedRow> staleRejected)
        {
            if (!File.Exists(path)) return;
            using (var sr = new StreamReader(path, Utf8NoBom))
            {
                string line;
                while ((line = sr.ReadLine()) != null)
                {
                    if (string.IsNullOrWhiteSpace(line)) continue;
                    var row = JsonConvert.DeserializeObject<PatchInputRow>(line);
                    if (row == null || string.IsNullOrWhiteSpace(row.Id)) continue;
                    if (string.IsNullOrWhiteSpace(row.ZhCn)) continue;

                    string rowEn = row.En ?? "";
                    if (targetEnById != null)
                    {
                        string curEn;
                        if (!targetEnById.TryGetValue(row.Id, out curEn))
                        {
                            staleRejected.Add(new StaleRejectedRow
                            {
                                Id = row.Id,
                                Layer = defaultLayerName,
                                Reason = "id_not_in_target",
                                StaleEn = rowEn,
                                CurrentEn = "",
                                StaleZhCn = row.ZhCn
                            });
                            continue;
                        }
                        if (!string.Equals(curEn, rowEn, StringComparison.Ordinal))
                        {
                            staleRejected.Add(new StaleRejectedRow
                            {
                                Id = row.Id,
                                Layer = defaultLayerName,
                                Reason = "en_mismatch_stale",
                                StaleEn = rowEn,
                                CurrentEn = curEn,
                                StaleZhCn = row.ZhCn
                            });
                            continue;
                        }
                    }

                    string tier = forceDefaultTier
                        ? defaultLayerName
                        : (!string.IsNullOrWhiteSpace(row.Tier) ? row.Tier : defaultLayerName);

                    target[row.Id] = new MergedPatchRow
                    {
                        Id = row.Id,
                        En = rowEn,
                        ZhCn = row.ZhCn,
                        SourceTier = tier
                    };
                }
            }
        }

        static void LoadHiddenBackfillLayer(
            string path,
            Dictionary<string, string> targetEnById,
            Dictionary<string, string> targetZhById,
            Dictionary<string, MergedPatchRow> target,
            List<StaleRejectedRow> staleRejected)
        {
            if (!File.Exists(path)) return;
            using (var sr = new StreamReader(path, Utf8NoBom))
            {
                string line;
                while ((line = sr.ReadLine()) != null)
                {
                    if (string.IsNullOrWhiteSpace(line)) continue;
                    var row = JsonConvert.DeserializeObject<PatchInputRow>(line);
                    if (row == null || string.IsNullOrWhiteSpace(row.Id)) continue;
                    if (string.IsNullOrWhiteSpace(row.ZhCn)) continue;

                    if (targetEnById != null)
                    {
                        string curEn;
                        if (!targetEnById.TryGetValue(row.Id, out curEn))
                        {
                            staleRejected.Add(new StaleRejectedRow
                            {
                                Id = row.Id,
                                Layer = "hidden_item_backfill",
                                Reason = "id_not_in_target",
                                StaleEn = "",
                                CurrentEn = "",
                                StaleZhCn = row.ZhCn
                            });
                            continue;
                        }
                        if (!string.IsNullOrWhiteSpace(curEn))
                        {
                            continue;
                        }
                        string curZh;
                        if (targetZhById != null && targetZhById.TryGetValue(row.Id, out curZh) && !string.IsNullOrWhiteSpace(curZh))
                        {
                            continue;
                        }
                    }

                    if (target.ContainsKey(row.Id))
                        continue;

                    target[row.Id] = new MergedPatchRow
                    {
                        Id = row.Id,
                        En = "",
                        RefEn = string.IsNullOrWhiteSpace(row.RefEn) ? null : row.RefEn,
                        ZhCn = row.ZhCn,
                        SourceTier = "hidden_item_backfill"
                    };
                }
            }
        }

        static void LoadHiddenBackfillTwLayer(
            string path,
            Dictionary<string, string> targetEnById,
            Dictionary<string, string> targetTwById,
            Dictionary<string, MergedPatchTwRow> target,
            List<StaleRejectedRow> staleRejected)
        {
            if (!File.Exists(path)) return;
            using (var sr = new StreamReader(path, Utf8NoBom))
            {
                string line;
                while ((line = sr.ReadLine()) != null)
                {
                    if (string.IsNullOrWhiteSpace(line)) continue;
                    var row = JsonConvert.DeserializeObject<PatchInputRow>(line);
                    if (row == null || string.IsNullOrWhiteSpace(row.Id)) continue;
                    if (string.IsNullOrWhiteSpace(row.ZhTw)) continue;

                    if (targetEnById != null)
                    {
                        string curEn;
                        if (!targetEnById.TryGetValue(row.Id, out curEn))
                        {
                            staleRejected.Add(new StaleRejectedRow
                            {
                                Id = row.Id,
                                Layer = "hidden_item_backfill_tw",
                                Reason = "id_not_in_target",
                                StaleEn = "",
                                CurrentEn = "",
                                StaleZhTw = row.ZhTw
                            });
                            continue;
                        }
                        if (!string.IsNullOrWhiteSpace(curEn))
                        {
                            continue;
                        }
                        string curTw;
                        if (targetTwById != null && targetTwById.TryGetValue(row.Id, out curTw) && !string.IsNullOrWhiteSpace(curTw))
                        {
                            continue;
                        }
                    }

                    if (target.ContainsKey(row.Id))
                        continue;

                    target[row.Id] = new MergedPatchTwRow
                    {
                        Id = row.Id,
                        En = "",
                        RefEn = string.IsNullOrWhiteSpace(row.RefEn) ? null : row.RefEn,
                        ZhTw = row.ZhTw,
                        SourceTier = "hidden_item_backfill"
                    };
                }
            }
        }

        static string GetTextAssetValue(LocalizedTextAssetInput item, bool useTw)
        {
            return useTw ? item.ZhTw : item.ZhCn;
        }

        static Dictionary<string, string> BuildSafeTextAssetsMap(string oldPath, string targetPath, bool useTw)
        {
            var map = new Dictionary<string, string>(StringComparer.Ordinal);
            if (string.IsNullOrEmpty(oldPath) || !File.Exists(oldPath)) return map;

            var oldList = JsonConvert.DeserializeObject<List<LocalizedTextAssetInput>>(File.ReadAllText(oldPath, Utf8NoBom));
            if (oldList == null) return map;

            var oldByName = new Dictionary<string, LocalizedTextAssetInput>(StringComparer.Ordinal);
            foreach (var item in oldList)
            {
                if (!string.IsNullOrWhiteSpace(item.AssetName))
                    oldByName[item.AssetName] = item;
            }

            if (!string.IsNullOrEmpty(targetPath) && File.Exists(targetPath))
            {
                var tgtList = JsonConvert.DeserializeObject<List<LocalizedTextAssetInput>>(File.ReadAllText(targetPath, Utf8NoBom));
                if (tgtList != null)
                {
                    foreach (var tgt in tgtList)
                    {
                        if (string.IsNullOrWhiteSpace(tgt.AssetName)) continue;
                        string tgtVal = GetTextAssetValue(tgt, useTw);
                        if (!string.IsNullOrWhiteSpace(tgtVal))
                        {
                            map[tgt.AssetName] = tgtVal;
                            continue;
                        }
                        LocalizedTextAssetInput oldItem;
                        string oldVal = oldByName.TryGetValue(tgt.AssetName, out oldItem) ? GetTextAssetValue(oldItem, useTw) : null;
                        if (oldItem != null &&
                            !string.IsNullOrWhiteSpace(oldVal) &&
                            NormalizeBom(tgt.En) == NormalizeBom(oldItem.En))
                        {
                            map[tgt.AssetName] = oldVal;
                        }
                        else
                        {
                            Console.WriteLine(string.Format("LocalizedTextAsset ({0}) changed or missing in target, keeping EN: {1}",
                                useTw ? "zh_tw" : "zh_cn", tgt.AssetName));
                        }
                    }
                }
                return map;
            }

            foreach (var item in oldList)
            {
                string val = GetTextAssetValue(item, useTw);
                if (!string.IsNullOrWhiteSpace(item.AssetName) && !string.IsNullOrWhiteSpace(val))
                    map[item.AssetName] = val;
            }
            return map;
        }

        static string NormalizeBom(string s)
        {
            if (string.IsNullOrEmpty(s)) return "";
            if (s[0] == '\uFEFF') s = s.Substring(1);
            return s.Replace("\r\n", "\n");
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
    }
}
