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

    public class GlossaryFile
    {
        [JsonProperty("terms")] public List<GlossaryTerm> Terms { get; set; }
    }

    public class GlossaryTerm
    {
        [JsonProperty("en")] public string En { get; set; }
        [JsonProperty("en_variants")] public List<string> EnVariants { get; set; }
        [JsonProperty("zh_cn")] public string ZhCn { get; set; }
        [JsonProperty("zh_cn_aliases")] public List<string> ZhCnAliases { get; set; }
        [JsonProperty("lock_exact")] public bool LockExact { get; set; }
        [JsonProperty("domain")] public string Domain { get; set; }
        [JsonProperty("notes")] public string Notes { get; set; }
    }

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

    public class AutoMatchedEntry
    {
        [JsonProperty("id")] public string Id { get; set; }
        [JsonProperty("category")] public string Category { get; set; }
        [JsonProperty("asset_name")] public string AssetName { get; set; }
        [JsonProperty("tier")] public string Tier { get; set; }
        [JsonProperty("en")] public string En { get; set; }
        [JsonProperty("zh_cn")] public string ZhCn { get; set; }
        [JsonProperty("zh_tw")] public string ZhTw { get; set; }
        [JsonProperty("official_zh_cn")] public string OfficialZhCn { get; set; }
        [JsonProperty("matched_from_id")] public string MatchedFromId { get; set; }
        [JsonProperty("sources")] public List<SourceLoc> Sources { get; set; }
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
        [JsonProperty("official_zh_cn")] public string OfficialZhCn { get; set; }
        [JsonProperty("prev_override_en")] public string PrevOverrideEn { get; set; }
        [JsonProperty("prev_override_zh_cn")] public string PrevOverrideZhCn { get; set; }
        [JsonProperty("zh_cn")] public string ZhCn { get; set; }
        [JsonProperty("placeholders")] public List<string> Placeholders { get; set; }
        [JsonProperty("candidates")] public List<FuzzyHit> Candidates { get; set; }
        [JsonProperty("matched_glossary")] public List<GlossaryMatch> MatchedGlossary { get; set; }
        [JsonProperty("sources")] public List<SourceLoc> Sources { get; set; }
    }

    public class OfficialSnapshotEntry
    {
        [JsonProperty("id")] public string Id { get; set; }
        [JsonProperty("en")] public string En { get; set; }
        [JsonProperty("zh_cn")] public string ZhCn { get; set; }
        [JsonProperty("source_tier")] public string SourceTier { get; set; }
    }

    public class OfficialOldBetaDiffRow
    {
        public string Id;
        public string Category;
        public string En;
        public string OldZhCn;
        public string OfficialZhCn;
        public string MatchedGlossary;
    }

    class IndexedBaseline
    {
        public CanonicalEntry Entry;
        public HashSet<string> Trigrams;
        public HashSet<string> Words;
    }

    class CompiledGlossary
    {
        public GlossaryTerm Term;
        public List<Regex> Patterns;
    }

    class Program
    {
        static readonly UTF8Encoding Utf8NoBom = new UTF8Encoding(false);
        static readonly UTF8Encoding Utf8Bom = new UTF8Encoding(true);
        static readonly Regex PlaceholderRegex = new Regex(@"(\{\d+(?::[^}]*)?\}|<[^>]+>|\{[^{}|]+\|[^{}|]+\}|%[sdif])", RegexOptions.Compiled);
        static readonly Regex WhitespaceRegex = new Regex(@"\s+", RegexOptions.Compiled);
        static readonly Regex StripMarkupForEnCheckRegex = new Regex(@"(<[^>]+>|\[[^\]]+\]|\{\d+(?::[^}]*)?\})", RegexOptions.Compiled);
        static readonly Regex AlphaWordRegex = new Regex(@"[A-Za-z]{2,}", RegexOptions.Compiled);
        static readonly Regex RomanNumeralRegex = new Regex(@"^[IVXLCDM]+$", RegexOptions.IgnoreCase | RegexOptions.Compiled);

        static int Main(string[] args)
        {
            string baselinePath = null;
            string tmDir = null;
            string glossaryPath = null;
            string prevOverridesPath = null;
            string targetPath = null;
            string outDir = null;

            for (int i = 0; i < args.Length; i++)
            {
                if (args[i] == "--baseline" && i + 1 < args.Length) baselinePath = args[++i];
                else if (args[i] == "--tm-dir" && i + 1 < args.Length) tmDir = args[++i];
                else if (args[i] == "--glossary" && i + 1 < args.Length) glossaryPath = args[++i];
                else if (args[i] == "--prev-overrides" && i + 1 < args.Length) prevOverridesPath = args[++i];
                else if (args[i] == "--target" && i + 1 < args.Length) targetPath = args[++i];
                else if (args[i] == "--out-dir" && i + 1 < args.Length) outDir = args[++i];
            }

            if (string.IsNullOrEmpty(baselinePath) || string.IsNullOrEmpty(tmDir) ||
                string.IsNullOrEmpty(targetPath) || string.IsNullOrEmpty(outDir))
            {
                Console.Error.WriteLine("Usage: DiffAndMatch.exe --baseline <localized_messages.jsonl> --tm-dir <kb\\tm> --glossary <glossary.json> [--prev-overrides <overrides.jsonl>] --target <target_raw.jsonl> --out-dir <dir>");
                return 1;
            }

            Directory.CreateDirectory(outDir);

            // 1. Load baseline canonical entries
            var baselineById = new Dictionary<string, CanonicalEntry>(StringComparer.Ordinal);
            var fuzzyCorpus = new List<IndexedBaseline>();
            var trigramPosting = new Dictionary<string, List<int>>(StringComparer.Ordinal);

            using (var sr = new StreamReader(baselinePath, Utf8NoBom))
            {
                string line;
                while ((line = sr.ReadLine()) != null)
                {
                    if (string.IsNullOrWhiteSpace(line)) continue;
                    var e = JsonConvert.DeserializeObject<CanonicalEntry>(line);
                    baselineById[e.Id] = e;
                    if (e.Status == "translated" && !string.IsNullOrWhiteSpace(e.EnNorm))
                    {
                        var tris = BuildTrigrams(e.EnNorm);
                        var words = BuildWords(e.EnNorm);
                        int idx = fuzzyCorpus.Count;
                        fuzzyCorpus.Add(new IndexedBaseline { Entry = e, Trigrams = tris, Words = words });
                        foreach (var t in tris)
                        {
                            List<int> post;
                            if (!trigramPosting.TryGetValue(t, out post))
                            {
                                post = new List<int>();
                                trigramPosting[t] = post;
                            }
                            post.Add(idx);
                        }
                    }
                }
            }

            // 2. Load TM exact & norm maps
            var tmByEnExact = LoadJsonOrDefault<Dictionary<string, List<TmByEnExactHit>>>(
                Path.Combine(tmDir, "tm_by_en_exact.json")) ?? new Dictionary<string, List<TmByEnExactHit>>(StringComparer.Ordinal);
            var tmByEnNorm = LoadJsonOrDefault<Dictionary<string, List<TmByEnNormHit>>>(
                Path.Combine(tmDir, "tm_by_en_norm.json")) ?? new Dictionary<string, List<TmByEnNormHit>>(StringComparer.Ordinal);

            // 3. Load Glossary
            var compiledGlossary = LoadGlossary(glossaryPath);
            // Only explicitly locked, standalone labels outrank historical translations.
            var lockedLabels = compiledGlossary.Where(g => g.Term.LockExact)
                .ToDictionary(g => g.Term.En.Trim(), g => g.Term.ZhCn.Trim(), StringComparer.OrdinalIgnoreCase);

            // 3b. Load previous Open Beta overrides (hotfix continuity)
            var prevOverridesById = new Dictionary<string, CanonicalEntry>(StringComparer.Ordinal);
            if (!string.IsNullOrEmpty(prevOverridesPath) && File.Exists(prevOverridesPath))
            {
                using (var sr = new StreamReader(prevOverridesPath, Utf8NoBom))
                {
                    string line;
                    while ((line = sr.ReadLine()) != null)
                    {
                        if (string.IsNullOrWhiteSpace(line)) continue;
                        var ov = JsonConvert.DeserializeObject<CanonicalEntry>(line);
                        if (ov != null && !string.IsNullOrWhiteSpace(ov.Id) && !string.IsNullOrWhiteSpace(ov.ZhCn))
                        {
                            prevOverridesById[ov.Id] = ov;
                        }
                    }
                }
            }

            // 4. Deduplicate target raw entries (supports both raw JSONL and canonical JSONL)
            var targetEntries = LoadAndDeduplicateTarget(targetPath);
            var targetIds = new HashSet<string>(targetEntries.Select(t => t.Id), StringComparer.Ordinal);

            var autoMatched = new List<AutoMatchedEntry>();
            var toTranslate = new List<ToTranslateEntry>();
            var officialSnapshot = new List<OfficialSnapshotEntry>();
            var officialDiffFromOldBeta = new List<OfficialOldBetaDiffRow>();
            var tierCounts = new Dictionary<string, int>(StringComparer.Ordinal)
            {
                { "PREV_OPEN_BETA_OVERRIDE", 0 },
                { "GLOSSARY_EXACT", 0 },
                { "EXACT_ID_AND_EN", 0 },
                { "OFFICIAL_CHANGED_FROM_OLD_BETA", 0 },
                { "NEW_ID_EXACT_EN", 0 },
                { "NEW_ID_OFFICIAL_DIVERGED", 0 },
                { "NEW_ID_AMBIGUOUS_EN", 0 },
                { "ID_MATCH_EN_CHANGED", 0 },
                { "FUZZY_EN_MATCH", 0 },
                { "BRAND_NEW", 0 },
                { "EMPTY_EN", 0 }
            };

            int targetHasOfficialZh = 0;
            int targetOfficialMissing = 0;
            int targetOfficialSameAsEn = 0;
            int officialStaleAfterEnChange = 0;
            int officialChangedFromOldBeta = 0;
            int officialLockedLabelMismatch = 0;
            int officialRegressedToEn = 0;

            foreach (var tgt in targetEntries)
            {
                if (string.IsNullOrWhiteSpace(tgt.En))
                {
                    tierCounts["EMPTY_EN"]++;
                    continue;
                }

                string officialZh = tgt.ZhCn ?? "";
                string officialStatus = ClassifyOfficialZh(tgt.En, officialZh);
                if (officialStatus == "present") targetHasOfficialZh++;
                else if (officialStatus == "untranslated_same_as_en") targetOfficialSameAsEn++;
                else targetOfficialMissing++;

                CanonicalEntry snapBase;
                string snapTier = (baselineById.TryGetValue(tgt.Id, out snapBase) &&
                                   snapBase.En == tgt.En &&
                                   !string.IsNullOrWhiteSpace(snapBase.ZhCn) &&
                                   snapBase.ZhCn == officialZh)
                    ? "EXACT_ID_AND_EN"
                    : "official_basic_cn";
                officialSnapshot.Add(new OfficialSnapshotEntry
                {
                    Id = tgt.Id,
                    En = tgt.En,
                    ZhCn = officialZh,
                    SourceTier = snapTier
                });

                CanonicalEntry ovEntry;
                CanonicalEntry staleOv = null;
                if (prevOverridesById.TryGetValue(tgt.Id, out ovEntry))
                {
                    if (ovEntry.En == tgt.En)
                    {
                        tierCounts["PREV_OPEN_BETA_OVERRIDE"]++;
                        autoMatched.Add(new AutoMatchedEntry
                        {
                            Id = tgt.Id,
                            Category = tgt.Category,
                            AssetName = tgt.AssetName,
                            Tier = "PREV_OPEN_BETA_OVERRIDE",
                            En = tgt.En,
                            ZhCn = ovEntry.ZhCn,
                            ZhTw = ovEntry.ZhTw ?? "",
                            OfficialZhCn = officialZh,
                            MatchedFromId = ovEntry.Id,
                            Sources = tgt.Sources
                        });
                        continue;
                    }
                    else
                    {
                        staleOv = ovEntry;
                    }
                }

                string lockedZh;
                if (lockedLabels.TryGetValue(tgt.En.Trim(), out lockedZh))
                {
                    if (officialStatus == "present" && officialZh.Trim() != lockedZh)
                        officialLockedLabelMismatch++;
                    tierCounts["GLOSSARY_EXACT"]++;
                    autoMatched.Add(new AutoMatchedEntry
                    {
                        Id = tgt.Id,
                        Category = tgt.Category,
                        AssetName = tgt.AssetName,
                        Tier = "GLOSSARY_EXACT",
                        En = tgt.En,
                        ZhCn = lockedZh,
                        ZhTw = "",
                        OfficialZhCn = officialZh,
                        MatchedFromId = "",
                        Sources = tgt.Sources
                    });
                    continue;
                }

                CanonicalEntry baseEntry;
                if (baselineById.TryGetValue(tgt.Id, out baseEntry))
                {
                    if (baseEntry.En == tgt.En && !string.IsNullOrWhiteSpace(baseEntry.ZhCn))
                    {
                        if (officialStatus == "present" && officialZh != baseEntry.ZhCn)
                        {
                            tierCounts["OFFICIAL_CHANGED_FROM_OLD_BETA"]++;
                            officialChangedFromOldBeta++;
                            var glossMatches = MatchGlossary(tgt.En, compiledGlossary);
                            toTranslate.Add(new ToTranslateEntry
                            {
                                Id = tgt.Id,
                                Category = tgt.Category,
                                AssetName = tgt.AssetName,
                                Tier = "OFFICIAL_CHANGED_FROM_OLD_BETA",
                                Flag = "official_changed_from_old_beta",
                                En = tgt.En,
                                OldEn = baseEntry.En,
                                OldZhCn = baseEntry.ZhCn,
                                OfficialZhCn = officialZh,
                                PrevOverrideEn = staleOv != null ? staleOv.En : "",
                                PrevOverrideZhCn = staleOv != null ? staleOv.ZhCn : "",
                                ZhCn = "",
                                Placeholders = tgt.Placeholders,
                                Candidates = new List<FuzzyHit>(),
                                MatchedGlossary = glossMatches,
                                Sources = tgt.Sources
                            });
                            officialDiffFromOldBeta.Add(new OfficialOldBetaDiffRow
                            {
                                Id = tgt.Id,
                                Category = tgt.Category,
                                En = tgt.En,
                                OldZhCn = baseEntry.ZhCn,
                                OfficialZhCn = officialZh,
                                MatchedGlossary = string.Join("; ", glossMatches.Select(g => g.En + " -> " + g.ZhCn))
                            });
                            continue;
                        }

                        if (officialStatus == "untranslated_same_as_en" && baseEntry.ZhCn != baseEntry.En)
                            officialRegressedToEn++;

                        tierCounts["EXACT_ID_AND_EN"]++;
                        autoMatched.Add(new AutoMatchedEntry
                        {
                            Id = tgt.Id,
                            Category = tgt.Category,
                            AssetName = tgt.AssetName,
                            Tier = "EXACT_ID_AND_EN",
                            En = tgt.En,
                            ZhCn = baseEntry.ZhCn,
                            ZhTw = baseEntry.ZhTw,
                            OfficialZhCn = officialZh,
                            MatchedFromId = baseEntry.Id,
                            Sources = tgt.Sources
                        });
                        continue;
                    }
                    else
                    {
                        // ID exists in baseline, but EN changed OR baseline had no ZH translation
                        string updateFlag;
                        if (!string.IsNullOrWhiteSpace(baseEntry.ZhCn) && officialStatus == "present" && officialZh == baseEntry.ZhCn)
                        {
                            updateFlag = "official_stale_after_en_change";
                            officialStaleAfterEnChange++;
                        }
                        else if (officialStatus == "present")
                        {
                            updateFlag = "needs_proofread_updated";
                        }
                        else if (officialStatus == "untranslated_same_as_en")
                        {
                            updateFlag = "official_untranslated_en";
                        }
                        else
                        {
                            updateFlag = "needs_update";
                        }

                        tierCounts["ID_MATCH_EN_CHANGED"]++;
                        toTranslate.Add(new ToTranslateEntry
                        {
                            Id = tgt.Id,
                            Category = tgt.Category,
                            AssetName = tgt.AssetName,
                            Tier = "ID_MATCH_EN_CHANGED",
                            Flag = updateFlag,
                            En = tgt.En,
                            OldEn = baseEntry.En,
                            OldZhCn = baseEntry.ZhCn ?? "",
                            OfficialZhCn = officialZh,
                            PrevOverrideEn = staleOv != null ? staleOv.En : "",
                            PrevOverrideZhCn = staleOv != null ? staleOv.ZhCn : "",
                            ZhCn = "",
                            Placeholders = tgt.Placeholders,
                            Candidates = new List<FuzzyHit>(),
                            MatchedGlossary = MatchGlossary(tgt.En, compiledGlossary),
                            Sources = tgt.Sources
                        });
                        continue;
                    }
                }

                // Tier 2: NEW_ID_EXACT_EN
                List<TmByEnExactHit> exactHits;
                if (tmByEnExact.TryGetValue(tgt.En, out exactHits) && exactHits.Count > 0)
                {
                    var distinctZh = exactHits.Select(h => h.ZhCn).Distinct(StringComparer.Ordinal).ToList();
                    if (distinctZh.Count == 1)
                    {
                        if (officialStatus == "present" && officialZh != exactHits[0].ZhCn)
                        {
                            tierCounts["NEW_ID_OFFICIAL_DIVERGED"]++;
                            toTranslate.Add(new ToTranslateEntry
                            {
                                Id = tgt.Id,
                                Category = tgt.Category,
                                AssetName = tgt.AssetName,
                                Tier = "NEW_ID_EXACT_EN",
                                Flag = "needs_proofread_divergence",
                                En = tgt.En,
                                OldEn = tgt.En,
                                OldZhCn = exactHits[0].ZhCn,
                                OfficialZhCn = officialZh,
                                PrevOverrideEn = staleOv != null ? staleOv.En : "",
                                PrevOverrideZhCn = staleOv != null ? staleOv.ZhCn : "",
                                ZhCn = "",
                                Placeholders = tgt.Placeholders,
                                Candidates = new List<FuzzyHit>(),
                                MatchedGlossary = MatchGlossary(tgt.En, compiledGlossary),
                                Sources = tgt.Sources
                            });
                            continue;
                        }

                        tierCounts["NEW_ID_EXACT_EN"]++;
                        autoMatched.Add(new AutoMatchedEntry
                        {
                            Id = tgt.Id,
                            Category = tgt.Category,
                            AssetName = tgt.AssetName,
                            Tier = "NEW_ID_EXACT_EN",
                            En = tgt.En,
                            ZhCn = exactHits[0].ZhCn,
                            ZhTw = exactHits[0].ZhTw,
                            OfficialZhCn = officialZh,
                            MatchedFromId = exactHits[0].Id,
                            Sources = tgt.Sources
                        });
                        continue;
                    }
                    else
                    {
                        tierCounts["NEW_ID_AMBIGUOUS_EN"]++;
                        toTranslate.Add(new ToTranslateEntry
                        {
                            Id = tgt.Id,
                            Category = tgt.Category,
                            AssetName = tgt.AssetName,
                            Tier = "NEW_ID_EXACT_EN",
                            Flag = "needs_disambiguation",
                            En = tgt.En,
                            OldEn = "",
                            OldZhCn = "",
                            OfficialZhCn = officialZh,
                            PrevOverrideEn = staleOv != null ? staleOv.En : "",
                            PrevOverrideZhCn = staleOv != null ? staleOv.ZhCn : "",
                            ZhCn = "",
                            Placeholders = tgt.Placeholders,
                            Candidates = exactHits.Select(h => new FuzzyHit
                            {
                                Id = h.Id,
                                En = tgt.En,
                                ZhCn = h.ZhCn,
                                Score = 1.0
                            }).ToList(),
                            MatchedGlossary = MatchGlossary(tgt.En, compiledGlossary),
                            Sources = tgt.Sources
                        });
                        continue;
                    }
                }

                // Tier 4: FUZZY_EN_MATCH (normalized exact OR Dice >= 0.65)
                var fuzzyHits = FindFuzzyHits(tgt.En, tgt.EnNorm, tmByEnNorm, fuzzyCorpus, trigramPosting);
                if (fuzzyHits.Count > 0)
                {
                    string fuzzyFlag = officialStatus == "present"
                        ? "needs_proofread_fuzzy"
                        : (officialStatus == "untranslated_same_as_en" ? "official_untranslated_en" : "needs_translation_fuzzy");
                    tierCounts["FUZZY_EN_MATCH"]++;
                    toTranslate.Add(new ToTranslateEntry
                    {
                        Id = tgt.Id,
                        Category = tgt.Category,
                        AssetName = tgt.AssetName,
                        Tier = "FUZZY_EN_MATCH",
                        Flag = fuzzyFlag,
                        En = tgt.En,
                        OldEn = "",
                        OldZhCn = "",
                        OfficialZhCn = officialZh,
                        PrevOverrideEn = staleOv != null ? staleOv.En : "",
                        PrevOverrideZhCn = staleOv != null ? staleOv.ZhCn : "",
                        ZhCn = "",
                        Placeholders = tgt.Placeholders,
                        Candidates = fuzzyHits,
                        MatchedGlossary = MatchGlossary(tgt.En, compiledGlossary),
                        Sources = tgt.Sources
                    });
                    continue;
                }

                // Tier 5: BRAND_NEW
                string brandNewFlag = officialStatus == "present"
                    ? "needs_proofread_new"
                    : (officialStatus == "untranslated_same_as_en" ? "official_untranslated_en" : "needs_translation");
                tierCounts["BRAND_NEW"]++;
                toTranslate.Add(new ToTranslateEntry
                {
                    Id = tgt.Id,
                    Category = tgt.Category,
                    AssetName = tgt.AssetName,
                    Tier = "BRAND_NEW",
                    Flag = brandNewFlag,
                    En = tgt.En,
                    OldEn = "",
                    OldZhCn = "",
                    OfficialZhCn = officialZh,
                    PrevOverrideEn = staleOv != null ? staleOv.En : "",
                    PrevOverrideZhCn = staleOv != null ? staleOv.ZhCn : "",
                    ZhCn = "",
                    Placeholders = tgt.Placeholders,
                    Candidates = new List<FuzzyHit>(),
                    MatchedGlossary = MatchGlossary(tgt.En, compiledGlossary),
                    Sources = tgt.Sources
                });
            }

            var removedIds = baselineById.Keys.Where(k => !targetIds.Contains(k)).OrderBy(k => k, StringComparer.Ordinal).ToList();

            // Write outputs
            using (var sw = new StreamWriter(Path.Combine(outDir, "auto_matched.jsonl"), false, Utf8NoBom))
            {
                foreach (var a in autoMatched) sw.WriteLine(JsonConvert.SerializeObject(a));
            }

            using (var sw = new StreamWriter(Path.Combine(outDir, "to_translate.jsonl"), false, Utf8NoBom))
            {
                foreach (var t in toTranslate) sw.WriteLine(JsonConvert.SerializeObject(t));
            }

            using (var sw = new StreamWriter(Path.Combine(outDir, "to_translate.tsv"), false, Utf8Bom))
            {
                sw.WriteLine("id\tcategory\ttier\tflag\ten\told_en\told_zh_cn\tofficial_zh_cn\tprev_override_en\tprev_override_zh_cn\tfuzzy_suggestions\tglossary_terms\tplaceholders\tzh_cn");
                foreach (var t in toTranslate)
                {
                    string fuzzyStr = string.Join(" | ", t.Candidates.Select(c => string.Format("[{0:0.00}] {1} => {2}", c.Score, c.En, c.ZhCn)));
                    string glossStr = string.Join("; ", t.MatchedGlossary.Select(g => g.En + " -> " + g.ZhCn));
                    string phStr = string.Join(", ", t.Placeholders);
                    sw.WriteLine(string.Join("\t", new[]
                    {
                        EscapeTsv(t.Id),
                        EscapeTsv(t.Category),
                        EscapeTsv(t.Tier),
                        EscapeTsv(t.Flag),
                        EscapeTsv(t.En),
                        EscapeTsv(t.OldEn),
                        EscapeTsv(t.OldZhCn),
                        EscapeTsv(t.OfficialZhCn),
                        EscapeTsv(t.PrevOverrideEn),
                        EscapeTsv(t.PrevOverrideZhCn),
                        EscapeTsv(fuzzyStr),
                        EscapeTsv(glossStr),
                        EscapeTsv(phStr),
                        EscapeTsv(t.ZhCn)
                    }));
                }
            }

            string snapshotPath = Path.Combine(outDir, "official_cn_snapshot.jsonl");
            if (targetHasOfficialZh > 0)
            {
                using (var sw = new StreamWriter(snapshotPath, false, Utf8NoBom))
                {
                    foreach (var s in officialSnapshot) sw.WriteLine(JsonConvert.SerializeObject(s));
                }
            }
            else if (File.Exists(snapshotPath))
            {
                File.Delete(snapshotPath);
            }

            string officialDiffPath = Path.Combine(outDir, "official_diff_from_old_beta.tsv");
            if (officialDiffFromOldBeta.Count > 0)
            {
                using (var sw = new StreamWriter(officialDiffPath, false, Utf8Bom))
                {
                    sw.WriteLine("id\tcategory\ten\told_zh_cn\tofficial_zh_cn\tglossary_terms");
                    foreach (var d in officialDiffFromOldBeta)
                    {
                        sw.WriteLine(string.Join("\t", new[]
                        {
                            EscapeTsv(d.Id),
                            EscapeTsv(d.Category),
                            EscapeTsv(d.En),
                            EscapeTsv(d.OldZhCn),
                            EscapeTsv(d.OfficialZhCn),
                            EscapeTsv(d.MatchedGlossary)
                        }));
                    }
                }
            }
            else if (File.Exists(officialDiffPath))
            {
                File.Delete(officialDiffPath);
            }

            var catCounts = toTranslate
                .GroupBy(t => t.Category)
                .OrderByDescending(g => g.Count())
                .ToDictionary(g => g.Key, g => g.Count());

            var summary = new
            {
                generated_at_utc = DateTime.UtcNow.ToString("o"),
                target_canonical_count = targetEntries.Count,
                auto_matched_count = autoMatched.Count,
                to_translate_count = toTranslate.Count,
                removed_from_baseline_count = removedIds.Count,
                tier_counts = tierCounts,
                official_cn_audit = new
                {
                    detected_official_cn_pack = targetHasOfficialZh > 0,
                    target_has_official_zh = targetHasOfficialZh,
                    target_official_missing = targetOfficialMissing,
                    target_official_same_as_en = targetOfficialSameAsEn,
                    official_stale_after_en_change = officialStaleAfterEnChange,
                    official_changed_from_old_beta = officialChangedFromOldBeta,
                    official_locked_label_mismatch = officialLockedLabelMismatch,
                    official_regressed_to_en = officialRegressedToEn
                },
                to_translate_by_category = catCounts,
                removed_ids_sample = removedIds.Take(100).ToList()
            };
            File.WriteAllText(Path.Combine(outDir, "diff_summary.json"), JsonConvert.SerializeObject(summary, Formatting.Indented), Utf8NoBom);

            var md = new StringBuilder();
            md.AppendLine("# Open Beta Diff & Match Summary (vs 旧公测)");
            md.AppendLine();
            md.AppendLine("- Target canonical entries: **" + targetEntries.Count + "**");
            md.AppendLine("- Auto-matched (ready to reuse): **" + autoMatched.Count + "**");
            md.AppendLine("- Needs translation / review: **" + toTranslate.Count + "**");
            md.AppendLine("- Removed from baseline: **" + removedIds.Count + "**");
            md.AppendLine();
            md.AppendLine("## Official Basic CN Audit");
            md.AppendLine("- Detected official CN pack: **" + (targetHasOfficialZh > 0 ? "Yes" : "No (english_only)") + "**");
            md.AppendLine("- Target has official ZH-CN: **" + targetHasOfficialZh + "**");
            md.AppendLine("- Target official missing (empty): **" + targetOfficialMissing + "**");
            md.AppendLine("- Target official untranslated (same as EN): **" + targetOfficialSameAsEn + "**");
            md.AppendLine("- Official stale after EN changed: **" + officialStaleAfterEnChange + "**");
            md.AppendLine("- Official changed from old_beta (EN unchanged): **" + officialChangedFromOldBeta + "**");
            md.AppendLine("- Official locked-label mismatch: **" + officialLockedLabelMismatch + "**");
            md.AppendLine("- Official regressed to EN (vs old_beta ZH): **" + officialRegressedToEn + "**");
            md.AppendLine();
            md.AppendLine("## Breakdown by Tier");
            foreach (var kv in tierCounts) md.AppendLine("- `" + kv.Key + "`: " + kv.Value);
            md.AppendLine();
            md.AppendLine("## Top Categories Requiring Translation / Proofreading");
            foreach (var kv in catCounts.Take(20)) md.AppendLine("- `" + kv.Key + "`: " + kv.Value);
            File.WriteAllText(Path.Combine(outDir, "diff_summary.md"), md.ToString(), Utf8NoBom);

            Console.WriteLine(string.Format(
                "Diff complete: target={0}, auto_matched={1}, to_translate={2}, removed={3}",
                targetEntries.Count, autoMatched.Count, toTranslate.Count, removedIds.Count));
            return 0;
        }

        static List<CanonicalEntry> LoadAndDeduplicateTarget(string targetPath)
        {
            var map = new Dictionary<string, CanonicalEntry>(StringComparer.Ordinal);
            var list = new List<CanonicalEntry>();
            using (var sr = new StreamReader(targetPath, Utf8NoBom))
            {
                string line;
                while ((line = sr.ReadLine()) != null)
                {
                    if (string.IsNullOrWhiteSpace(line)) continue;
                    var raw = JsonConvert.DeserializeObject<RawLocalizedEntry>(line);
                    string en = raw.En ?? "";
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
                    if (!map.TryGetValue(key, out existing))
                    {
                        var entry = new CanonicalEntry
                        {
                            Id = key,
                            AssetName = raw.AssetName ?? "",
                            Category = DeriveCategory(key),
                            En = en,
                            ZhCn = raw.ZhCn ?? "",
                            ZhTw = raw.ZhTw ?? "",
                            EnNorm = NormalizeEn(en),
                            EnHash = enHash,
                            Placeholders = ExtractPlaceholders(en),
                            Sources = new List<SourceLoc> { src }
                        };
                        map[key] = entry;
                        list.Add(entry);
                    }
                    else
                    {
                        existing.Sources.Add(src);
                        if (string.IsNullOrWhiteSpace(existing.ZhCn) && !string.IsNullOrWhiteSpace(raw.ZhCn))
                            existing.ZhCn = raw.ZhCn;
                        if (string.IsNullOrWhiteSpace(existing.ZhTw) && !string.IsNullOrWhiteSpace(raw.ZhTw))
                            existing.ZhTw = raw.ZhTw;
                    }
                }
            }
            return list;
        }

        static string ClassifyOfficialZh(string en, string zh)
        {
            if (string.IsNullOrWhiteSpace(zh)) return "missing";
            string enTrim = (en ?? "").Trim();
            string zhTrim = zh.Trim();
            if (string.Equals(enTrim, zhTrim, StringComparison.Ordinal))
            {
                string strippedEn = StripMarkupForEnCheckRegex.Replace(enTrim, "").Trim();
                if (AlphaWordRegex.IsMatch(strippedEn) && !RomanNumeralRegex.IsMatch(strippedEn))
                    return "untranslated_same_as_en";
            }
            return "present";
        }

        static List<FuzzyHit> FindFuzzyHits(
            string en,
            string enNorm,
            Dictionary<string, List<TmByEnNormHit>> tmByEnNorm,
            List<IndexedBaseline> corpus,
            Dictionary<string, List<int>> trigramPosting)
        {
            var hits = new List<FuzzyHit>();
            var seenZh = new HashSet<string>(StringComparer.Ordinal);

            List<TmByEnNormHit> normHits;
            if (!string.IsNullOrEmpty(enNorm) && tmByEnNorm.TryGetValue(enNorm, out normHits))
            {
                foreach (var nh in normHits)
                {
                    if (seenZh.Add(nh.En + "\u0001" + nh.ZhCn))
                    {
                        hits.Add(new FuzzyHit
                        {
                            Id = nh.Ids.FirstOrDefault() ?? "",
                            En = nh.En,
                            ZhCn = nh.ZhCn,
                            Score = 0.99
                        });
                    }
                }
                if (hits.Count > 0) return hits.Take(3).ToList();
            }

            if (string.IsNullOrEmpty(enNorm) || enNorm.Length < 4) return hits;

            var qTris = BuildTrigrams(enNorm);
            var qWords = BuildWords(enNorm);
            if (qTris.Count == 0) return hits;

            var candidateCounts = new Dictionary<int, int>();
            foreach (var t in qTris)
            {
                List<int> post;
                if (!trigramPosting.TryGetValue(t, out post)) continue;
                if (post.Count > 1500) continue; // skip hyper-common trigrams like "the"
                foreach (int idx in post)
                {
                    int c;
                    candidateCounts.TryGetValue(idx, out c);
                    candidateCounts[idx] = c + 1;
                }
            }

            var topCandidates = candidateCounts
                .OrderByDescending(kv => kv.Value)
                .Take(80)
                .Select(kv => kv.Key);

            var scored = new List<FuzzyHit>();
            foreach (int idx in topCandidates)
            {
                var item = corpus[idx];
                double triDice = DiceSimilarity(qTris, item.Trigrams);
                double wordDice = DiceSimilarity(qWords, item.Words);
                double score = Math.Max(triDice, wordDice);
                if (score >= 0.65)
                {
                    scored.Add(new FuzzyHit
                    {
                        Id = item.Entry.Id,
                        En = item.Entry.En,
                        ZhCn = item.Entry.ZhCn,
                        Score = Math.Round(score, 3)
                    });
                }
            }

            return scored
                .OrderByDescending(h => h.Score)
                .GroupBy(h => h.En + "\u0001" + h.ZhCn)
                .Select(g => g.First())
                .Take(3)
                .ToList();
        }

        static List<CompiledGlossary> LoadGlossary(string path)
        {
            var result = new List<CompiledGlossary>();
            if (string.IsNullOrEmpty(path)) return result;
            var gf = JsonConvert.DeserializeObject<GlossaryFile>(File.ReadAllText(path, Utf8NoBom));
            if (gf == null || gf.Terms == null) return result;

            foreach (var t in gf.Terms)
            {
                var forms = new List<string>();
                if (!string.IsNullOrWhiteSpace(t.En)) forms.Add(t.En.Trim());
                if (t.EnVariants != null) forms.AddRange(t.EnVariants.Where(v => !string.IsNullOrWhiteSpace(v)).Select(v => v.Trim()));
                var patterns = forms.Distinct(StringComparer.OrdinalIgnoreCase)
                    .Select(f => new Regex(@"\b" + Regex.Escape(f) + @"\b", RegexOptions.IgnoreCase | RegexOptions.Compiled))
                    .ToList();
                result.Add(new CompiledGlossary { Term = t, Patterns = patterns });
            }
            return result;
        }

        static List<GlossaryMatch> MatchGlossary(string en, List<CompiledGlossary> glossary)
        {
            var matches = new List<GlossaryMatch>();
            if (string.IsNullOrEmpty(en)) return matches;
            foreach (var cg in glossary)
            {
                if (cg.Patterns.Any(rx => rx.IsMatch(en)))
                {
                    matches.Add(new GlossaryMatch
                    {
                        En = cg.Term.En,
                        ZhCn = cg.Term.ZhCn,
                        Domain = cg.Term.Domain,
                        Notes = cg.Term.Notes
                    });
                }
            }
            return matches;
        }

        static HashSet<string> BuildTrigrams(string s)
        {
            var set = new HashSet<string>(StringComparer.Ordinal);
            if (string.IsNullOrEmpty(s)) return set;
            if (s.Length <= 3) { set.Add(s); return set; }
            for (int i = 0; i <= s.Length - 3; i++) set.Add(s.Substring(i, 3));
            return set;
        }

        static HashSet<string> BuildWords(string s)
        {
            var set = new HashSet<string>(StringComparer.Ordinal);
            if (string.IsNullOrEmpty(s)) return set;
            foreach (Match m in Regex.Matches(s, @"[a-z0-9']+")) set.Add(m.Value);
            return set;
        }

        static double DiceSimilarity(HashSet<string> a, HashSet<string> b)
        {
            if (a.Count == 0 || b.Count == 0) return 0.0;
            int inter = 0;
            foreach (var x in a) if (b.Contains(x)) inter++;
            return (2.0 * inter) / (a.Count + b.Count);
        }

        static T LoadJsonOrDefault<T>(string path) where T : class
        {
            if (!File.Exists(path)) return null;
            return JsonConvert.DeserializeObject<T>(File.ReadAllText(path, Utf8NoBom));
        }

        static string DeriveCategory(string id)
        {
            if (string.IsNullOrEmpty(id) || id.StartsWith("__noid__:")) return "uncategorized";
            var parts = id.Split('.');
            return parts.Length >= 2 ? parts[0] + "." + parts[1] : parts[0];
        }

        static string NormalizeEn(string s)
        {
            if (string.IsNullOrEmpty(s)) return "";
            string noTags = Regex.Replace(s, @"<[^>]+>", "");
            return WhitespaceRegex.Replace(noTags.Trim(), " ").ToLowerInvariant();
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
                if (!list.Contains(m.Value)) list.Add(m.Value);
            return list;
        }

        static string EscapeTsv(string s)
        {
            if (string.IsNullOrEmpty(s)) return "";
            return s.Replace("\r\n", "\\n").Replace("\n", "\\n").Replace("\r", "\\n").Replace("\t", "\\t");
        }
    }
}
