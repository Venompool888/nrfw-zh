using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text;
using Newtonsoft.Json;

namespace NrfwTools
{
    public class PatchInputRow
    {
        [JsonProperty("id")] public string Id { get; set; }
        [JsonProperty("en")] public string En { get; set; }
        [JsonProperty("zh_cn")] public string ZhCn { get; set; }
        [JsonProperty("tier")] public string Tier { get; set; }
    }

    public class MergedPatchRow
    {
        [JsonProperty("id")] public string Id { get; set; }
        [JsonProperty("en")] public string En { get; set; }
        [JsonProperty("zh_cn")] public string ZhCn { get; set; }
        [JsonProperty("source_tier")] public string SourceTier { get; set; }
    }

    public class LocalizedTextAssetInput
    {
        [JsonProperty("asset_name")] public string AssetName { get; set; }
        [JsonProperty("en")] public string En { get; set; }
        [JsonProperty("zh_cn")] public string ZhCn { get; set; }
    }

    class Program
    {
        static readonly UTF8Encoding Utf8NoBom = new UTF8Encoding(false);

        static int Main(string[] args)
        {
            string autoPath = null;
            string translatedPath = null;
            string overridesPath = null;
            string textAssetsPath = null;
            string outJsonl = null;
            string outRuntime = null;

            for (int i = 0; i < args.Length; i++)
            {
                if (args[i] == "--auto" && i + 1 < args.Length) autoPath = args[++i];
                else if (args[i] == "--translated" && i + 1 < args.Length) translatedPath = args[++i];
                else if (args[i] == "--overrides" && i + 1 < args.Length) overridesPath = args[++i];
                else if (args[i] == "--text-assets" && i + 1 < args.Length) textAssetsPath = args[++i];
                else if (args[i] == "--out-jsonl" && i + 1 < args.Length) outJsonl = args[++i];
                else if (args[i] == "--out-runtime" && i + 1 < args.Length) outRuntime = args[++i];
            }

            if (string.IsNullOrEmpty(autoPath) || string.IsNullOrEmpty(outJsonl) || string.IsNullOrEmpty(outRuntime))
            {
                Console.Error.WriteLine("Usage: MergePatch.exe --auto <auto_matched.jsonl> [--translated <file.jsonl>] [--overrides <overrides.jsonl>] [--text-assets <localized_text_assets.json>] --out-jsonl <merged_patch.jsonl> --out-runtime <runtime_patch.json>");
                return 1;
            }

            var merged = new Dictionary<string, MergedPatchRow>(StringComparer.Ordinal);

            LoadLayer(autoPath, "auto_matched", merged);
            if (!string.IsNullOrEmpty(translatedPath) && File.Exists(translatedPath))
                LoadLayer(translatedPath, "translated", merged);
            if (!string.IsNullOrEmpty(overridesPath) && File.Exists(overridesPath))
                LoadLayer(overridesPath, "override", merged);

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

            // Build runtime_patch.json: by_id (all entries) + by_en (only unambiguous EN -> ZH mappings)
            var byId = new Dictionary<string, string>(StringComparer.Ordinal);
            var enCandidates = new Dictionary<string, HashSet<string>>(StringComparer.Ordinal);

            foreach (var row in ordered)
            {
                if (!string.IsNullOrWhiteSpace(row.Id) && !row.Id.StartsWith("__noid__:", StringComparison.Ordinal))
                {
                    byId[row.Id] = row.ZhCn;
                }

                if (!string.IsNullOrWhiteSpace(row.En))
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
            foreach (var kv in enCandidates)
            {
                if (kv.Value.Count == 1)
                {
                    byEn[kv.Key] = kv.Value.First();
                }
                else
                {
                    skippedAmbiguousEn++;
                }
            }

            var textAssetsMap = new Dictionary<string, string>(StringComparer.Ordinal);
            if (!string.IsNullOrEmpty(textAssetsPath) && File.Exists(textAssetsPath))
            {
                var list = JsonConvert.DeserializeObject<List<LocalizedTextAssetInput>>(
                    File.ReadAllText(textAssetsPath, Utf8NoBom));
                if (list != null)
                {
                    foreach (var item in list)
                    {
                        if (!string.IsNullOrWhiteSpace(item.AssetName) && !string.IsNullOrWhiteSpace(item.ZhCn))
                        {
                            textAssetsMap[item.AssetName] = item.ZhCn;
                        }
                    }
                }
            }

            var runtimeObj = new
            {
                schema_version = 1,
                generated_at_utc = DateTime.UtcNow.ToString("o"),
                entry_count = ordered.Count,
                by_id_count = byId.Count,
                by_en_count = byEn.Count,
                skipped_ambiguous_en_count = skippedAmbiguousEn,
                text_asset_count = textAssetsMap.Count,
                by_id = byId,
                by_en = byEn,
                text_assets = textAssetsMap
            };

            string runtimeDir = Path.GetDirectoryName(outRuntime);
            if (!string.IsNullOrEmpty(runtimeDir)) Directory.CreateDirectory(runtimeDir);
            File.WriteAllText(outRuntime, JsonConvert.SerializeObject(runtimeObj, Formatting.Indented), Utf8NoBom);

            Console.WriteLine(string.Format(
                "Merge complete: total={0}, by_id={1}, by_en={2} (skipped ambiguous={3}), text_assets={4}",
                ordered.Count, byId.Count, byEn.Count, skippedAmbiguousEn, textAssetsMap.Count));

            return 0;
        }

        static void LoadLayer(string path, string defaultLayerName, Dictionary<string, MergedPatchRow> target)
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

                    target[row.Id] = new MergedPatchRow
                    {
                        Id = row.Id,
                        En = row.En ?? "",
                        ZhCn = row.ZhCn,
                        SourceTier = !string.IsNullOrWhiteSpace(row.Tier) ? row.Tier : defaultLayerName
                    };
                }
            }
        }
    }
}
