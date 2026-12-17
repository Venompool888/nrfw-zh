using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text;
using AssetsTools.NET;
using AssetsTools.NET.Extra;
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

    public class LocalizedTextAssetEntry
    {
        [JsonProperty("bundle")] public string Bundle { get; set; }
        [JsonProperty("serialized_file")] public string SerializedFile { get; set; }
        [JsonProperty("path_id")] public long PathId { get; set; }
        [JsonProperty("asset_name")] public string AssetName { get; set; }
        [JsonProperty("en_path_id")] public long EnPathId { get; set; }
        [JsonProperty("zh_cn_path_id")] public long ZhCnPathId { get; set; }
        [JsonProperty("zh_tw_path_id")] public long ZhTwPathId { get; set; }
        [JsonProperty("en")] public string En { get; set; }
        [JsonProperty("zh_cn")] public string ZhCn { get; set; }
        [JsonProperty("zh_tw")] public string ZhTw { get; set; }
    }

    public class StringResourceEntry
    {
        [JsonProperty("guid")] public string Guid { get; set; }
        [JsonProperty("en")] public string En { get; set; }
    }

    public class ExtraTextAuditEntry
    {
        [JsonProperty("bundle")] public string Bundle { get; set; }
        [JsonProperty("serialized_file")] public string SerializedFile { get; set; }
        [JsonProperty("path_id")] public long PathId { get; set; }
        [JsonProperty("asset_name")] public string AssetName { get; set; }
        [JsonProperty("type")] public string Type { get; set; }
        [JsonProperty("npc_name")] public string NpcName { get; set; }
        [JsonProperty("fallback_text")] public string FallbackText { get; set; }
        [JsonProperty("text_message_path_id")] public long TextMessagePathId { get; set; }
        [JsonProperty("npc_override_path_id")] public long NpcOverridePathId { get; set; }
    }

    public class BundleStats
    {
        [JsonProperty("bundle")] public string Bundle { get; set; }
        [JsonProperty("size_bytes")] public long SizeBytes { get; set; }
        [JsonProperty("serialized_files")] public int SerializedFiles { get; set; }
        [JsonProperty("localized_messages")] public int LocalizedMessages { get; set; }
        [JsonProperty("localized_text_assets")] public int LocalizedTextAssets { get; set; }
        [JsonProperty("subtitle_audit_hits")] public int SubtitleAuditHits { get; set; }
    }

    public class ExtractionManifest
    {
        [JsonProperty("label")] public string Label { get; set; }
        [JsonProperty("extracted_at_utc")] public string ExtractedAtUtc { get; set; }
        [JsonProperty("game_dir")] public string GameDir { get; set; }
        [JsonProperty("unity_version")] public string UnityVersion { get; set; }
        [JsonProperty("detected_mode")] public string DetectedMode { get; set; }
        [JsonProperty("raw_localized_message_count")] public int RawLocalizedMessageCount { get; set; }
        [JsonProperty("localized_text_asset_count")] public int LocalizedTextAssetCount { get; set; }
        [JsonProperty("legacy_string_resource_count")] public int LegacyStringResourceCount { get; set; }
        [JsonProperty("extra_text_audit_count")] public int ExtraTextAuditCount { get; set; }
        [JsonProperty("bundles")] public List<BundleStats> Bundles { get; set; }
    }

    class Program
    {
        static readonly UTF8Encoding Utf8NoBom = new UTF8Encoding(false);

        static int Main(string[] args)
        {
            string gameDir = null;
            string outDir = null;
            string label = "build";
            int minCount = 1;

            for (int i = 0; i < args.Length; i++)
            {
                if (args[i] == "--game-dir" && i + 1 < args.Length) gameDir = args[++i];
                else if (args[i] == "--out-dir" && i + 1 < args.Length) outDir = args[++i];
                else if (args[i] == "--label" && i + 1 < args.Length) label = args[++i];
                else if (args[i] == "--min-count" && i + 1 < args.Length) int.TryParse(args[++i], out minCount);
            }

            if (string.IsNullOrEmpty(gameDir) || string.IsNullOrEmpty(outDir))
            {
                Console.Error.WriteLine("Usage: ExtractLocalization.exe --game-dir <dir> --out-dir <dir> [--label <name>] [--min-count <n>]");
                return 1;
            }

            if (!Directory.Exists(gameDir))
            {
                Console.Error.WriteLine("Game directory not found: " + gameDir);
                return 1;
            }

            string dataDir = Path.Combine(gameDir, "NoRestForTheWicked_Data");
            if (!Directory.Exists(dataDir))
            {
                Console.Error.WriteLine("NoRestForTheWicked_Data not found under: " + gameDir);
                return 1;
            }

            Directory.CreateDirectory(outDir);

            string rawPath = Path.Combine(outDir, "localized_messages_raw.jsonl");
            string textAssetPath = Path.Combine(outDir, "localized_text_assets.json");
            string legacyPath = Path.Combine(outDir, "string_resources_legacy.jsonl");
            string auditPath = Path.Combine(outDir, "extra_text_audit.jsonl");
            string manifestPath = Path.Combine(outDir, "manifest.json");

            var manifest = new ExtractionManifest
            {
                Label = label,
                ExtractedAtUtc = DateTime.UtcNow.ToString("o"),
                GameDir = gameDir,
                Bundles = new List<BundleStats>()
            };

            var textAssets = new List<LocalizedTextAssetEntry>();
            bool sawZhCn = false;
            var diagSchemas = new HashSet<string>(StringComparer.Ordinal);

            using (var rawWriter = new StreamWriter(rawPath, false, Utf8NoBom))
            using (var legacyWriter = new StreamWriter(legacyPath, false, Utf8NoBom))
            using (var auditWriter = new StreamWriter(auditPath, false, Utf8NoBom))
            {
                var am = new AssetsManager();
                am.UseMonoTemplateFieldCache = true;

                // Source A: globalgamemanagers.assets + resources.assets
                bool hasIdHash = DetectLocalizedMessageHasIdHash(am, dataDir);
                am.UnloadAll(true);

                bool resSawZhCn;
                var resStats = ExtractResourcesAssets(am, dataDir, rawWriter, legacyWriter, manifest, hasIdHash, out resSawZhCn);
                if (resSawZhCn) sawZhCn = true;
                manifest.Bundles.Add(resStats);
                am.UnloadAll(true);

                // Source B: All *.bundle under StreamingAssets/aa/StandaloneWindows64
                string aaDir = Path.Combine(dataDir, "StreamingAssets", "aa", "StandaloneWindows64");
                if (Directory.Exists(aaDir))
                {
                    var bundleFiles = Directory.GetFiles(aaDir, "*.bundle").OrderBy(p => p, StringComparer.OrdinalIgnoreCase).ToArray();
                    foreach (var bundleFile in bundleFiles)
                    {
                        bool bunSawZhCn;
                        var stats = ExtractBundle(am, bundleFile, rawWriter, textAssets, auditWriter, manifest, diagSchemas, out bunSawZhCn);
                        if (bunSawZhCn) sawZhCn = true;
                        manifest.Bundles.Add(stats);
                        am.UnloadAll(true);
                    }
                }
            }

            manifest.DetectedMode = sawZhCn ? "multilingual" : "english_only";

            File.WriteAllText(textAssetPath, JsonConvert.SerializeObject(textAssets, Formatting.Indented), Utf8NoBom);
            File.WriteAllText(manifestPath, JsonConvert.SerializeObject(manifest, Formatting.Indented), Utf8NoBom);

            Console.WriteLine(string.Format(
                "Extraction complete ({0}, mode={1}): LocalizedMessage={2}, LocalizedTextAsset={3}, LegacyStringResources={4}, ExtraAudit={5}",
                label,
                manifest.DetectedMode,
                manifest.RawLocalizedMessageCount,
                manifest.LocalizedTextAssetCount,
                manifest.LegacyStringResourceCount,
                manifest.ExtraTextAuditCount));

            if (manifest.RawLocalizedMessageCount < minCount)
            {
                Console.Error.WriteLine(string.Format(
                    "ERROR: Extracted only {0} LocalizedMessage entries (< min-count {1}). Aborting to prevent broken patch!",
                    manifest.RawLocalizedMessageCount, minCount));
                if (diagSchemas.Count > 0)
                {
                    Console.Error.WriteLine("Sample MonoBehaviour Level-1 schemas observed:");
                    foreach (var s in diagSchemas.Take(15))
                        Console.Error.WriteLine("  " + s);
                }
                return 3;
            }

            return 0;
        }

        static bool DetectLocalizedMessageHasIdHash(AssetsManager am, string dataDir)
        {
            string aaDir = Path.Combine(dataDir, "StreamingAssets", "aa", "StandaloneWindows64");
            if (!Directory.Exists(aaDir)) return false;

            var bundleFiles = Directory.GetFiles(aaDir, "*.bundle")
                .OrderBy(p =>
                {
                    string name = Path.GetFileName(p);
                    if (name.StartsWith("qdb_assets_all", StringComparison.OrdinalIgnoreCase)) return 0;
                    if (name.StartsWith("static_assets_all", StringComparison.OrdinalIgnoreCase)) return 1;
                    return 2;
                })
                .ThenBy(p => new FileInfo(p).Length)
                .ToArray();

            try
            {
                foreach (var bundlePath in bundleFiles)
                {
                    using (var fs = File.OpenRead(bundlePath))
                    {
                        try
                        {
                            var bun = am.LoadBundleFile(fs, "b", false);
                            var dirs = bun.file.BlockAndDirInfo.DirectoryInfos;
                            for (int d = 0; d < dirs.Count; d++)
                            {
                                string dirName = dirs[d].Name;
                                if (dirName.EndsWith(".resS", StringComparison.OrdinalIgnoreCase) ||
                                    dirName.EndsWith(".resource", StringComparison.OrdinalIgnoreCase))
                                {
                                    continue;
                                }

                                var afi = am.LoadAssetsFileFromBundle(bun, d, false);
                                var af = afi.file;
                                for (int i = 0; i < af.Metadata.TypeTreeTypes.Count; i++)
                                {
                                    var tt = af.Metadata.TypeTreeTypes[i];
                                    if (tt.TypeId != 114 || tt.Nodes == null) continue;

                                    bool hasStringId = false;
                                    bool hasStringEn = false;
                                    bool hasIdHash = false;
                                    foreach (var node in tt.Nodes)
                                    {
                                        if (node.Level != 1) continue;
                                        string n = node.GetNameString(tt.StringBufferBytes);
                                        string t = node.GetTypeString(tt.StringBufferBytes);
                                        if (n == "Id" && t == "string") hasStringId = true;
                                        else if (n == "English" && t == "string") hasStringEn = true;
                                        else if (n == "IdHash" && (t == "UInt64" || t == "SInt64")) hasIdHash = true;
                                    }

                                    if (hasStringId && hasStringEn)
                                    {
                                        return hasIdHash;
                                    }
                                }
                                am.UnloadAssetsFile(afi);
                            }
                        }
                        finally
                        {
                            am.UnloadAll(true);
                        }
                    }
                }
            }
            catch
            {
                // Fall back to legacy layout if schema probe fails.
            }
            finally
            {
                am.UnloadAll(true);
            }

            return false;
        }

        static BundleStats ExtractResourcesAssets(
            AssetsManager am,
            string dataDir,
            StreamWriter rawWriter,
            StreamWriter legacyWriter,
            ExtractionManifest manifest,
            bool hasIdHash,
            out bool sawZhCn)
        {
            sawZhCn = false;
            string ggmPath = Path.Combine(dataDir, "globalgamemanagers.assets");
            string resPath = Path.Combine(dataDir, "resources.assets");

            var stats = new BundleStats
            {
                Bundle = "resources.assets",
                SizeBytes = File.Exists(resPath) ? new FileInfo(resPath).Length : 0,
                SerializedFiles = File.Exists(resPath) ? 1 : 0
            };

            if (!File.Exists(ggmPath) || !File.Exists(resPath))
                return stats;

            var ggmInst = am.LoadAssetsFile(ggmPath, false);
            var ggm = ggmInst.file;
            manifest.UnityVersion = ggm.Metadata.UnityVersion;

            long lmScriptPid = 0;
            long sraScriptPid = 0;

            foreach (var info in ggm.AssetInfos)
            {
                if (info.TypeId != 115) continue;
                ggm.Reader.Position = info.GetAbsoluteByteOffset(ggm);
                string name = ggm.Reader.ReadCountStringInt32();
                if (name == "LocalizedMessage") lmScriptPid = info.PathId;
                else if (name == "StringResourcesAsset") sraScriptPid = info.PathId;
            }

            var resInst = am.LoadAssetsFile(resPath, false);
            var res = resInst.file;

            int lmScriptIdx = -1;
            int sraScriptIdx = -1;
            for (int i = 0; i < res.Metadata.ScriptTypes.Count; i++)
            {
                long pid = res.Metadata.ScriptTypes[i].PathId;
                if (pid == lmScriptPid && lmScriptPid != 0) lmScriptIdx = i;
                else if (pid == sraScriptPid && sraScriptPid != 0) sraScriptIdx = i;
            }

            var r = res.Reader;
            foreach (var info in res.AssetInfos)
            {
                if (info.TypeId != 114) continue;
                int sti = res.Metadata.TypeTreeTypes[info.TypeIdOrIndex].ScriptTypeIndex;

                if (sti == lmScriptIdx)
                {
                    long start = info.GetAbsoluteByteOffset(res);
                    long endOffset = start + info.ByteSize;
                    r.Position = start;
                    r.ReadInt32(); r.ReadInt64(); // m_GameObject
                    r.ReadByte(); r.Align();      // m_Enabled
                    r.ReadInt32(); r.ReadInt64(); // m_Script
                    string assetName = ReadAlignedStrSafe(r, endOffset);
                    string id = ReadAlignedStrSafe(r, endOffset);
                    if (hasIdHash && r.Position + 8 <= endOffset)
                    {
                        r.ReadUInt64();
                    }
                    string en = ReadAlignedStrSafe(r, endOffset);
                    ReadAlignedStrSafe(r, endOffset); // French
                    ReadAlignedStrSafe(r, endOffset); // Italian
                    ReadAlignedStrSafe(r, endOffset); // German
                    ReadAlignedStrSafe(r, endOffset); // Spanish
                    ReadAlignedStrSafe(r, endOffset); // BrazilianPortuguese
                    string zhTw = ReadAlignedStrSafe(r, endOffset);
                    bool hasZhCnField = r.Position + 4 <= endOffset;
                    string zhCn = ReadAlignedStrSafe(r, endOffset);
                    if (hasZhCnField && !string.IsNullOrEmpty(zhCn)) sawZhCn = true;

                    var entry = new RawLocalizedEntry
                    {
                        Bundle = "resources.assets",
                        SerializedFile = "resources.assets",
                        PathId = info.PathId,
                        AssetName = assetName,
                        Id = id,
                        En = en,
                        ZhCn = zhCn,
                        ZhTw = zhTw
                    };
                    rawWriter.WriteLine(JsonConvert.SerializeObject(entry));
                    stats.LocalizedMessages++;
                    manifest.RawLocalizedMessageCount++;
                }
                else if (sti == sraScriptIdx)
                {
                    long start = info.GetAbsoluteByteOffset(res);
                    r.Position = start;
                    r.ReadInt32(); r.ReadInt64();
                    r.ReadByte(); r.Align();
                    r.ReadInt32(); r.ReadInt64();
                    r.ReadCountStringInt32(); r.Align(); // m_Name
                    int count = r.ReadInt32();
                    for (int idx = 0; idx < count; idx++)
                    {
                        ulong d1 = r.ReadUInt64();
                        ulong d2 = r.ReadUInt64();
                        string val = r.ReadCountStringInt32();
                        r.Align();
                        var sr = new StringResourceEntry
                        {
                            Guid = d1.ToString("x16") + d2.ToString("x16"),
                            En = val
                        };
                        legacyWriter.WriteLine(JsonConvert.SerializeObject(sr));
                        manifest.LegacyStringResourceCount++;
                    }
                    long consumed = r.Position - start;
                    if (consumed != info.ByteSize)
                    {
                        Console.Error.WriteLine(string.Format(
                            "Warning: StringResourcesAsset consumed {0} bytes vs ByteSize {1}", consumed, info.ByteSize));
                    }
                }
            }

            return stats;
        }

        static BundleStats ExtractBundle(
            AssetsManager am,
            string bundlePath,
            StreamWriter rawWriter,
            List<LocalizedTextAssetEntry> textAssets,
            StreamWriter auditWriter,
            ExtractionManifest manifest,
            HashSet<string> diagSchemas,
            out bool sawZhCn)
        {
            sawZhCn = false;
            string bundleName = Path.GetFileName(bundlePath);
            var stats = new BundleStats
            {
                Bundle = bundleName,
                SizeBytes = new FileInfo(bundlePath).Length
            };

            Console.WriteLine("Scanning bundle: " + bundleName + " (" + Math.Round(stats.SizeBytes / (1024.0 * 1024.0), 1) + " MB)");
            using (var fs = File.OpenRead(bundlePath))
            {
                try
                {
                    var bun = am.LoadBundleFile(fs, "b", false);
                    var dirs = bun.file.BlockAndDirInfo.DirectoryInfos;

                    for (int d = 0; d < dirs.Count; d++)
            {
                string dirName = dirs[d].Name;
                if (dirName.EndsWith(".resS", StringComparison.OrdinalIgnoreCase) ||
                    dirName.EndsWith(".resource", StringComparison.OrdinalIgnoreCase))
                {
                    continue;
                }

                stats.SerializedFiles++;
                var afi = am.LoadAssetsFileFromBundle(bun, d, false);
                var af = afi.file;
                if (string.IsNullOrEmpty(manifest.UnityVersion))
                    manifest.UnityVersion = af.Metadata.UnityVersion;

                var lmTypeIndices = new HashSet<int>();
                var ltaTypeIndices = new HashSet<int>();
                var subAnimIndices = new HashSet<int>();

                for (int i = 0; i < af.Metadata.TypeTreeTypes.Count; i++)
                {
                    var tt = af.Metadata.TypeTreeTypes[i];
                    if (tt.TypeId != 114 || tt.Nodes == null) continue;

                    bool hasStringId = false, hasStringEn = false, hasTextAssetEn = false, hasZhCn = false;
                    bool hasTextMsg = false, hasFallback = false;
                    List<string> level1Fields = diagSchemas.Count < 15 ? new List<string>() : null;

                    foreach (var node in tt.Nodes)
                    {
                        if (node.Level != 1) continue;
                        string n = node.GetNameString(tt.StringBufferBytes);
                        string t = node.GetTypeString(tt.StringBufferBytes);
                        if (level1Fields != null) level1Fields.Add(t + ":" + n);

                        if (n == "Id" && t == "string") hasStringId = true;
                        else if (n == "English" && t == "string") hasStringEn = true;
                        else if (n == "English" && t.IndexOf("TextAsset", StringComparison.OrdinalIgnoreCase) >= 0) hasTextAssetEn = true;
                        else if (n == "SimplifiedChinese") hasZhCn = true;
                        else if (n == "TextMessage") hasTextMsg = true;
                        else if (n == "FallbackText") hasFallback = true;
                    }

                    if (level1Fields != null && (hasStringEn || hasStringId || hasTextAssetEn))
                    {
                        diagSchemas.Add(string.Join(", ", level1Fields));
                    }

                    if (hasStringId && hasStringEn)
                    {
                        lmTypeIndices.Add(i);
                        if (hasZhCn) sawZhCn = true;
                    }
                    else if (!hasStringId && hasTextAssetEn)
                    {
                        ltaTypeIndices.Add(i);
                    }

                    if (hasTextMsg && hasFallback)
                        subAnimIndices.Add(i);
                }

                if (lmTypeIndices.Count > 0 || ltaTypeIndices.Count > 0 || subAnimIndices.Count > 0)
                {
                    foreach (var info in af.AssetInfos)
                    {
                        if (lmTypeIndices.Contains(info.TypeIdOrIndex))
                        {
                            var bf = am.GetBaseField(afi, info);
                            if (bf == null) continue;
                            var entry = new RawLocalizedEntry
                            {
                                Bundle = bundleName,
                                SerializedFile = dirName,
                                PathId = info.PathId,
                                AssetName = SafeStr(bf["m_Name"]),
                                Id = SafeStr(bf["Id"]),
                                En = SafeStr(bf["English"]),
                                ZhCn = SafeStr(bf["SimplifiedChinese"]),
                                ZhTw = SafeStr(bf["TraditionalChinese"])
                            };
                            rawWriter.WriteLine(JsonConvert.SerializeObject(entry));
                            stats.LocalizedMessages++;
                            manifest.RawLocalizedMessageCount++;
                        }
                        else if (ltaTypeIndices.Contains(info.TypeIdOrIndex))
                        {
                            var bf = am.GetBaseField(afi, info);
                            if (bf == null) continue;
                            long enPid = SafePathId(bf["English"]);
                            long zhCnPid = SafePathId(bf["SimplifiedChinese"]);
                            long zhTwPid = SafePathId(bf["TraditionalChinese"]);

                            var lta = new LocalizedTextAssetEntry
                            {
                                Bundle = bundleName,
                                SerializedFile = dirName,
                                PathId = info.PathId,
                                AssetName = SafeStr(bf["m_Name"]),
                                EnPathId = enPid,
                                ZhCnPathId = zhCnPid,
                                ZhTwPathId = zhTwPid,
                                En = ReadTextAssetByPathId(am, afi, enPid),
                                ZhCn = ReadTextAssetByPathId(am, afi, zhCnPid),
                                ZhTw = ReadTextAssetByPathId(am, afi, zhTwPid)
                            };
                            textAssets.Add(lta);
                            stats.LocalizedTextAssets++;
                            manifest.LocalizedTextAssetCount++;
                        }
                        else if (subAnimIndices.Contains(info.TypeIdOrIndex))
                        {
                            var bf = am.GetBaseField(afi, info);
                            if (bf == null) continue;
                            long tmPid = SafePathId(bf["TextMessage"]);
                            long npcOverridePid = SafePathId(bf["LocalizedNpcNameOverride"]);
                            string fallback = SafeStr(bf["FallbackText"]);
                            string npcName = SafeStr(bf["NpcName"]);

                            if (tmPid == 0 && (!string.IsNullOrWhiteSpace(fallback) || !string.IsNullOrWhiteSpace(npcName)))
                            {
                                var audit = new ExtraTextAuditEntry
                                {
                                    Bundle = bundleName,
                                    SerializedFile = dirName,
                                    PathId = info.PathId,
                                    AssetName = SafeStr(bf["m_Name"]),
                                    Type = "SubtitleAnimator_NoTextMessage",
                                    NpcName = npcName,
                                    FallbackText = fallback,
                                    TextMessagePathId = tmPid,
                                    NpcOverridePathId = npcOverridePid
                                };
                                auditWriter.WriteLine(JsonConvert.SerializeObject(audit));
                                stats.SubtitleAuditHits++;
                                manifest.ExtraTextAuditCount++;
                            }
                        }
                    }
                }

                am.UnloadAssetsFile(afi);
                    }
                }
                finally
                {
                    am.UnloadAll(true);
                }
            }

            return stats;
        }

        static string ReadAlignedStrSafe(AssetsFileReader r, long endOffset)
        {
            if (r.Position + 4 > endOffset) return "";
            int len = r.ReadInt32();
            if (len < 0 || r.Position + len > endOffset)
            {
                throw new InvalidDataException(string.Format(
                    "Invalid aligned string length {0} at pos {1} (end {2})",
                    len, r.Position - 4, endOffset));
            }
            string s = len == 0 ? "" : Encoding.UTF8.GetString(r.ReadBytes(len));
            r.Align();
            return s ?? "";
        }

        static string SafeStr(AssetTypeValueField field)
        {
            if (field == null || field.IsDummy || field.Value == null) return "";
            if (field.Value.ValueType != AssetValueType.String) return "";
            return field.AsString ?? "";
        }

        static long SafePathId(AssetTypeValueField ptrField)
        {
            if (ptrField == null || ptrField.IsDummy) return 0;
            var pidField = ptrField["m_PathID"];
            if (pidField == null || pidField.IsDummy || pidField.Value == null) return 0;
            return pidField.AsLong;
        }

        static string ReadTextAssetByPathId(AssetsManager am, AssetsFileInstance afi, long pathId)
        {
            if (pathId == 0) return "";
            var info = afi.file.GetAssetInfo(pathId);
            if (info == null) return "";
            var bf = am.GetBaseField(afi, info);
            if (bf == null) return "";
            var scriptField = bf["m_Script"];
            if (scriptField == null || scriptField.IsDummy || scriptField.Value == null) return "";
            byte[] bytes = scriptField.AsByteArray;
            if (bytes == null || bytes.Length == 0) return "";
            string text = Encoding.UTF8.GetString(bytes);
            if (text.Length > 0 && text[0] == '\uFEFF') text = text.Substring(1);
            return text;
        }
    }
}
