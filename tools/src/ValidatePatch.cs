using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text;
using System.Text.RegularExpressions;
using Newtonsoft.Json;

namespace NrfwTools
{
    public class PatchEntry
    {
        [JsonProperty("id")] public string Id { get; set; }
        [JsonProperty("en")] public string En { get; set; }
        [JsonProperty("zh_cn")] public string ZhCn { get; set; }
        [JsonProperty("source_tier")] public string SourceTier { get; set; }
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
        [JsonProperty("strict")] public bool? Strict { get; set; }
        [JsonProperty("lock_exact")] public bool LockExact { get; set; }
    }

    public class ValidationIssue
    {
        [JsonProperty("id")] public string Id { get; set; }
        [JsonProperty("scope")] public string Scope { get; set; }
        [JsonProperty("source_tier")] public string SourceTier { get; set; }
        [JsonProperty("severity")] public string Severity { get; set; }
        [JsonProperty("category")] public string Category { get; set; }
        [JsonProperty("rule")] public string Rule { get; set; }
        [JsonProperty("detail")] public string Detail { get; set; }
        [JsonProperty("en")] public string En { get; set; }
        [JsonProperty("zh_cn")] public string ZhCn { get; set; }
    }

    class CompiledGlossary
    {
        public GlossaryTerm Term;
        public List<Regex> EnPatterns;
        public List<string> AcceptedZhForms;
    }

    class Program
    {
        static readonly UTF8Encoding Utf8NoBom = new UTF8Encoding(false);
        static readonly Regex FormatPlaceholderRegex = new Regex(@"\{\d+(?::[^}]*)?\}|%[sdif]", RegexOptions.Compiled);
        static readonly Regex BracketMacroRegex = new Regex(@"\[(?:\/s|![A-Za-z0-9_]+|[A-Za-z][A-Za-z0-9_]+)\]", RegexOptions.Compiled);
        static readonly Regex RichTagRegex = new Regex(@"<[^>]+>", RegexOptions.Compiled);
        static readonly Regex GenderTagRegex = new Regex(@"<%g\s*([^|>]*?)\s*\|\s*([^>]*?)\s*%>", RegexOptions.Compiled);

        static readonly HashSet<string> PairedRichTags = new HashSet<string>(StringComparer.OrdinalIgnoreCase)
        {
            "b", "i", "u", "s", "color", "style", "size", "sup", "sub", "mark",
            "align", "alpha", "noparse", "lowercase", "uppercase", "smallcaps",
            "nobr", "mspace", "font", "link", "indent", "margin", "voffset"
        };

        // Complete verified TMP_StyleSheet style names extracted from resources.assets.
        static readonly HashSet<string> ValidStyleNames = new HashSet<string>(StringComparer.Ordinal)
        {
            "Normal", "Body", "Heading", "HeadingMuted", "Highlight", "Muted", "Negative", "Positive", "Plagued",
            "bpicon", "bpbody", "bp", "subtext", "Quote", "Link", "Title",
            "Fire", "Ice", "Lightning", "Plague", "Physical", "Bleed", "Heavy",
            "HealthIcon", "PowerIcon", "AmberColor", "Barrier", "Trait", "True",
            "ClassOffensive", "ClassDefensive", "ClassUtility", "ClassAugment",
            "Insight", "InsightLarge", "copperIcon", "silverIcon", "goldenIcon", "poiseDamageIcon",
            "SimpleNumber", "NegativeNumber", "PositiveNumber", "DamageInstance",
            "TraitTerm", "TraitCondition", "TraitStat", "TraitAction", "TraitDamage", "TraitLoss",
            "TraitFire", "TraitIce", "TraitLightning", "TraitPlague", "TraitBleed", "TraitPhysical"
        };

        static readonly Dictionary<string, string> CanonicalStyleByLower =
            ValidStyleNames.ToDictionary(s => s.ToLowerInvariant(), s => s, StringComparer.Ordinal);

        // Verified visual styling styles allowed to be added/upgraded in zh_cn without failing richtext_tag_mismatch.
        static readonly HashSet<string> VisualEnhancementStyles = new HashSet<string>(StringComparer.Ordinal)
        {
            "Positive", "Negative", "PositiveNumber", "NegativeNumber",
            "TraitDamage", "TraitLoss", "SimpleNumber", "DamageInstance",
            "Highlight", "Heavy", "TraitStat", "TraitAction",
            "TraitTerm", "TraitCondition", "Trait", "Barrier",
            "Muted", "Body", "Plagued"
        };

        // Visual styles that may be added in zh_cn, but must never be dropped if present in EN.
        static readonly HashSet<string> ProtectedNoDropVisualStyles = new HashSet<string>(StringComparer.Ordinal)
        {
            "Heavy", "Plagued"
        };

        static readonly Regex HexColorValueRegex = new Regex(
            @"^#(?:[0-9A-Fa-f]{3}|[0-9A-Fa-f]{4}|[0-9A-Fa-f]{6}|[0-9A-Fa-f]{8})$",
            RegexOptions.Compiled);

        static readonly HashSet<string> LegacyTiers = new HashSet<string>(StringComparer.Ordinal)
        {
            "EXACT_ID_AND_EN",
            "NEW_ID_EXACT_EN",
            "auto_matched"
        };

        static int Main(string[] args)
        {
            string patchPath = null;
            string glossaryPath = null;
            string outReport = null;
            bool failOnLegacy = false;
            bool warnGlossary = false;

            for (int i = 0; i < args.Length; i++)
            {
                if (args[i] == "--patch" && i + 1 < args.Length) patchPath = args[++i];
                else if (args[i] == "--glossary" && i + 1 < args.Length) glossaryPath = args[++i];
                else if (args[i] == "--out-report" && i + 1 < args.Length) outReport = args[++i];
                else if (args[i] == "--fail-on-legacy") failOnLegacy = true;
                else if (args[i] == "--warn-glossary") warnGlossary = true;
            }

            if (string.IsNullOrEmpty(patchPath) || string.IsNullOrEmpty(outReport))
            {
                Console.Error.WriteLine("Usage: ValidatePatch.exe --patch <file.jsonl> --glossary <glossary.json> --out-report <report.json> [--fail-on-legacy] [--warn-glossary]");
                return 1;
            }

            var glossary = LoadGlossary(glossaryPath);
            var lockedLabels = glossary.Where(g => g.Term.LockExact)
                .ToDictionary(g => g.Term.En.Trim(), g => g.Term.ZhCn.Trim(), StringComparer.OrdinalIgnoreCase);
            var newIssues = new List<ValidationIssue>();
            var legacyIssues = new List<ValidationIssue>();
            int checkedCount = 0;

            using (var sr = new StreamReader(patchPath, Utf8NoBom))
            {
                string line;
                while ((line = sr.ReadLine()) != null)
                {
                    if (string.IsNullOrWhiteSpace(line)) continue;
                    var e = JsonConvert.DeserializeObject<PatchEntry>(line);
                    if (e == null) continue;
                    checkedCount++;

                    string en = e.En ?? "";
                    string zh = e.ZhCn ?? "";
                    string tier = string.IsNullOrWhiteSpace(e.SourceTier) ? "new" : e.SourceTier;
                    // A locked label is a current decision, even in an older cached auto-match.
                    string lockedZh;
                    bool locked = lockedLabels.TryGetValue(en.Trim(), out lockedZh);
                    string scope = !locked && LegacyTiers.Contains(tier) ? "legacy_baseline" : "new_translation";
                    var targetList = scope == "legacy_baseline" ? legacyIssues : newIssues;

                    if (string.IsNullOrWhiteSpace(en)) continue;

                    // 1. Empty / untranslated check
                    if (string.IsNullOrWhiteSpace(zh))
                    {
                        AddIssue(targetList, e.Id, scope, tier, "error", "structural", "empty_translation",
                            "zh_cn is empty while en is non-empty.", en, zh);
                        continue;
                    }

                    // 2. Format placeholder multiset parity ({0}, {0:0.0}, %s, etc.)
                    CheckMultisetParity(FormatPlaceholderRegex, en, zh, "placeholder", e.Id, scope, tier, en, zh, targetList);

                    // 3. Bracket macro multiset parity + [!s...]/[/s] balance ([action_dodge], [interact], [StatDamage], [!sPlague], [/s])
                    CheckMultisetParity(BracketMacroRegex, en, zh, "macro", e.Id, scope, tier, en, zh, targetList);
                    CheckBracketStyleBalance(zh, e.Id, scope, tier, en, targetList);

                    // 4. Rich-text tag count parity + stack nesting validation (ignoring <%g ... %>)
                    CheckRichTags(en, zh, e.Id, scope, tier, targetList);

                    // 5. Gender tag syntax check (<%g male | female %>)
                    CheckGenderTags(zh, e.Id, scope, tier, en, targetList);

                    // 6. Glossary compliance
                    if (locked)
                    {
                        if (zh.Trim() != lockedZh)
                            AddIssue(targetList, e.Id, scope, tier, warnGlossary ? "warning" : "error",
                                "glossary", "locked_label_mismatch", "Expected exact label: " + lockedZh, en, zh);
                        continue;
                    }
                    foreach (var cg in glossary)
                    {
                        if (cg.EnPatterns.Any(rx => rx.IsMatch(en)))
                        {
                            bool ok = cg.AcceptedZhForms.Any(f => zh.Contains(f));
                            if (!ok)
                            {
                                string sev = (cg.Term.Strict == true && !warnGlossary) ? "error" : "warning";
                                AddIssue(targetList, e.Id, scope, tier, sev, "glossary", "glossary_mismatch",
                                    string.Format("EN matches '{0}', expected one of [{1}] in zh_cn.",
                                        cg.Term.En, string.Join(", ", cg.AcceptedZhForms)),
                                    en, zh);
                            }
                        }
                    }

                    // 7. Extreme length ratio warning
                    if (zh.Length > en.Length * 2.5 + 20)
                    {
                        AddIssue(targetList, e.Id, scope, tier, "warning", "style", "length_ratio_high",
                            string.Format("zh_cn length ({0}) is unusually long vs en length ({1}).", zh.Length, en.Length),
                            en, zh);
                    }
                }
            }

            int newStructErrors = newIssues.Count(i => i.Severity == "error" && i.Category == "structural");
            int newGlossaryErrors = newIssues.Count(i => i.Severity == "error" && i.Category == "glossary");
            int newTotalErrors = newIssues.Count(i => i.Severity == "error");
            int newWarnings = newIssues.Count(i => i.Severity == "warning");

            int legacyErrors = legacyIssues.Count(i => i.Severity == "error");
            int legacyWarnings = legacyIssues.Count(i => i.Severity == "warning");

            var report = new
            {
                validated_at_utc = DateTime.UtcNow.ToString("o"),
                patch_file = patchPath,
                checked_entries = checkedCount,
                new_translation_error_count = newTotalErrors,
                new_structural_error_count = newStructErrors,
                new_glossary_error_count = newGlossaryErrors,
                new_warning_count = newWarnings,
                legacy_baseline_error_count = legacyErrors,
                legacy_baseline_warning_count = legacyWarnings,
                new_issues = newIssues,
                legacy_issues = legacyIssues
            };

            string outDir = Path.GetDirectoryName(outReport);
            if (!string.IsNullOrEmpty(outDir)) Directory.CreateDirectory(outDir);
            File.WriteAllText(outReport, JsonConvert.SerializeObject(report, Formatting.Indented), Utf8NoBom);

            Console.WriteLine(string.Format(
                "Validation complete: checked={0} | new_errors={1} (structural={2}, glossary={3}), new_warnings={4} | legacy_errors={5}, legacy_warnings={6}",
                checkedCount, newTotalErrors, newStructErrors, newGlossaryErrors, newWarnings, legacyErrors, legacyWarnings));

            bool shouldFail = newStructErrors > 0 || (!warnGlossary && newGlossaryErrors > 0) || (failOnLegacy && legacyErrors > 0);
            return shouldFail ? 2 : 0;
        }

        static void CheckMultisetParity(
            Regex rx,
            string en,
            string zh,
            string label,
            string id,
            string scope,
            string tier,
            string rawEn,
            string rawZh,
            List<ValidationIssue> issues)
        {
            var enCounts = ExtractCounts(rx, en);
            var zhCounts = ExtractCounts(rx, zh);

            foreach (var kv in enCounts)
            {
                int zhCnt;
                zhCounts.TryGetValue(kv.Key, out zhCnt);
                if (zhCnt < kv.Value)
                {
                    AddIssue(issues, id, scope, tier, "error", "structural", "missing_" + label,
                        string.Format("{0} '{1}' appears {2}x in en vs {3}x in zh_cn.", label, kv.Key, kv.Value, zhCnt),
                        rawEn, rawZh);
                }
                else if (zhCnt > kv.Value)
                {
                    AddIssue(issues, id, scope, tier, "error", "structural", "extra_" + label,
                        string.Format("{0} '{1}' appears {2}x in en vs {3}x in zh_cn.", label, kv.Key, kv.Value, zhCnt),
                        rawEn, rawZh);
                }
            }

            foreach (var kv in zhCounts)
            {
                if (!enCounts.ContainsKey(kv.Key))
                {
                    AddIssue(issues, id, scope, tier, "error", "structural", "extra_" + label,
                        string.Format("Unexpected {0} '{1}' ({2}x) in zh_cn.", label, kv.Key, kv.Value),
                        rawEn, rawZh);
                }
            }
        }

        static void CheckBracketStyleBalance(string zh, string id, string scope, string tier, string en, List<ValidationIssue> issues)
        {
            int depth = 0;
            foreach (Match m in BracketMacroRegex.Matches(zh))
            {
                string val = m.Value;
                if (val.StartsWith("[!s", StringComparison.Ordinal))
                {
                    depth++;
                }
                else if (val == "[/s]")
                {
                    depth--;
                    if (depth < 0)
                    {
                        AddIssue(issues, id, scope, tier, "error", "structural", "macro_nesting_error",
                            "Unmatched closing [/s] in zh_cn.", en, zh);
                        return;
                    }
                }
            }
            if (depth != 0)
            {
                AddIssue(issues, id, scope, tier, "error", "structural", "macro_nesting_error",
                    string.Format("Unclosed [!s...] style macro in zh_cn (depth={0}).", depth), en, zh);
            }
        }

        class ParsedRichTag
        {
            public string Raw;
            public bool IsClose;
            public bool IsSelfClosing;
            public string TagNameLower;
            public string AttrValue;
            public bool HasQuotes;
            public string CanonicalStyle;
        }

        static List<ParsedRichTag> ParseRichTags(string s)
        {
            var list = new List<ParsedRichTag>();
            foreach (Match m in RichTagRegex.Matches(s))
            {
                string raw = m.Value;
                if (raw.StartsWith("<%g", StringComparison.Ordinal)) continue;

                bool isSelfClosing = raw.EndsWith("/>", StringComparison.Ordinal);
                int innerLen = raw.Length - 2 - (isSelfClosing ? 1 : 0);
                string inner = innerLen > 0 ? raw.Substring(1, innerLen).Trim() : "";
                if (string.IsNullOrEmpty(inner)) continue;

                bool isClose = inner.StartsWith("/", StringComparison.Ordinal);
                string body = isClose ? inner.Substring(1).Trim() : inner;

                string tagName = body;
                string attrValue = null;
                bool hasQuotes = false;

                int eqIdx = body.IndexOf('=');
                int spIdx = body.IndexOf(' ');
                if (eqIdx >= 0 && (spIdx < 0 || eqIdx < spIdx))
                {
                    tagName = body.Substring(0, eqIdx).Trim();
                    attrValue = body.Substring(eqIdx + 1).Trim();
                    hasQuotes = attrValue.IndexOf('"') >= 0 || attrValue.IndexOf('\'') >= 0;
                }
                else if (spIdx >= 0)
                {
                    tagName = body.Substring(0, spIdx).Trim();
                    attrValue = body.Substring(spIdx + 1).Trim();
                }

                string tagNameLower = tagName.ToLowerInvariant();
                string canonicalStyle = null;
                if (!isClose && tagNameLower == "style" && !string.IsNullOrEmpty(attrValue))
                {
                    string unquoted = attrValue.Trim('"', '\'').Trim();
                    CanonicalStyleByLower.TryGetValue(unquoted.ToLowerInvariant(), out canonicalStyle);
                }

                list.Add(new ParsedRichTag
                {
                    Raw = raw,
                    IsClose = isClose,
                    IsSelfClosing = isSelfClosing,
                    TagNameLower = tagNameLower,
                    AttrValue = attrValue,
                    HasQuotes = hasQuotes,
                    CanonicalStyle = canonicalStyle
                });
            }
            return list;
        }

        static bool IsAllowedNestedStylePair(string outerStyle, string innerStyle)
        {
            if (outerStyle == "bp")
            {
                return innerStyle == "muted" || innerStyle == "Muted"
                    || innerStyle == "plagued" || innerStyle == "Plagued"
                    || innerStyle == "negative" || innerStyle == "Negative";
            }
            if (outerStyle == "Heading")
            {
                return innerStyle == "Muted" || innerStyle == "muted";
            }
            return false;
        }

        static void ClassifyStrictAndProtectedTags(
            List<ParsedRichTag> tags,
            Dictionary<string, int> strictCounts,
            Dictionary<string, int> protectedVisualCounts)
        {
            foreach (var t in tags)
            {
                if (t.IsClose && (t.TagNameLower == "style" || t.TagNameLower == "color"))
                    continue;

                if (!t.IsClose && t.TagNameLower == "style")
                {
                    string styleKey = t.CanonicalStyle ?? (t.AttrValue != null ? t.AttrValue.Trim('"', '\'').Trim() : "");
                    if (VisualEnhancementStyles.Contains(styleKey))
                    {
                        if (ProtectedNoDropVisualStyles.Contains(styleKey))
                        {
                            int pc;
                            protectedVisualCounts.TryGetValue(styleKey, out pc);
                            protectedVisualCounts[styleKey] = pc + 1;
                        }
                        continue;
                    }

                    string normTag = "<style=" + styleKey + ">";
                    int sc;
                    strictCounts.TryGetValue(normTag, out sc);
                    strictCounts[normTag] = sc + 1;
                    continue;
                }

                if (!t.IsClose && t.TagNameLower == "color" &&
                    !string.IsNullOrEmpty(t.AttrValue) &&
                    HexColorValueRegex.IsMatch(t.AttrValue))
                {
                    continue;
                }

                int c;
                strictCounts.TryGetValue(t.Raw, out c);
                strictCounts[t.Raw] = c + 1;
            }
        }

        static void CheckRichTags(string en, string zh, string id, string scope, string tier, List<ValidationIssue> issues)
        {
            var enParsed = ParseRichTags(en);
            var zhParsed = ParseRichTags(zh);
            bool isLegacy = scope == "legacy_baseline";
            var enRawSet = new HashSet<string>(enParsed.Select(t => t.Raw), StringComparer.Ordinal);

            // 1. Validate <style=...> and <color=...> syntax/whitelist in zh_cn
            foreach (var t in zhParsed)
            {
                if (t.IsClose) continue;
                if (t.TagNameLower == "style")
                {
                    if (string.IsNullOrEmpty(t.AttrValue))
                    {
                        AddIssue(issues, id, scope, tier, "error", "structural", "invalid_style_tag",
                            string.Format("Malformed style tag '{0}' in zh_cn.", t.Raw), en, zh);
                    }
                    else if (t.HasQuotes)
                    {
                        if (!isLegacy || !enRawSet.Contains(t.Raw))
                        {
                            AddIssue(issues, id, scope, tier, "error", "structural", "invalid_style_tag",
                                string.Format("Quoted style tag '{0}' is invalid in zh_cn; use unquoted canonical style name.", t.Raw),
                                en, zh);
                        }
                    }
                    else if (!ValidStyleNames.Contains(t.AttrValue))
                    {
                        if (t.CanonicalStyle != null)
                        {
                            if (!isLegacy || !enRawSet.Contains(t.Raw))
                            {
                                AddIssue(issues, id, scope, tier, "error", "structural", "invalid_style_tag",
                                    string.Format("Non-canonical style casing '{0}' in zh_cn; use '<style={1}>'.", t.Raw, t.CanonicalStyle),
                                    en, zh);
                            }
                        }
                        else if (!isLegacy || !enRawSet.Contains(t.Raw))
                        {
                            AddIssue(issues, id, scope, tier, "error", "structural", "invalid_style_tag",
                                string.Format("Unknown TMP_StyleSheet style '{0}' in zh_cn.", t.Raw), en, zh);
                        }
                    }
                }
                else if (t.TagNameLower == "color")
                {
                    if (string.IsNullOrEmpty(t.AttrValue))
                    {
                        AddIssue(issues, id, scope, tier, "error", "structural", "invalid_color_tag",
                            string.Format("Malformed color tag '{0}' in zh_cn.", t.Raw), en, zh);
                    }
                    else if (!HexColorValueRegex.IsMatch(t.AttrValue) && !enRawSet.Contains(t.Raw))
                    {
                        AddIssue(issues, id, scope, tier, "error", "structural", "invalid_color_tag",
                            string.Format("Invalid or unlisted color tag '{0}' in zh_cn (expected <color=#RRGGBB> or matching EN).", t.Raw),
                            en, zh);
                    }
                }
            }

            // 2. Parity check for structural/functional/elemental tags + no-drop check for Heavy/Plagued
            var enStrict = new Dictionary<string, int>(StringComparer.Ordinal);
            var zhStrict = new Dictionary<string, int>(StringComparer.Ordinal);
            var enProtected = new Dictionary<string, int>(StringComparer.Ordinal);
            var zhProtected = new Dictionary<string, int>(StringComparer.Ordinal);

            ClassifyStrictAndProtectedTags(enParsed, enStrict, enProtected);
            ClassifyStrictAndProtectedTags(zhParsed, zhStrict, zhProtected);

            foreach (var kv in enProtected)
            {
                int zhCnt;
                zhProtected.TryGetValue(kv.Key, out zhCnt);
                if (zhCnt < kv.Value)
                {
                    AddIssue(issues, id, scope, tier, "error", "structural", "richtext_tag_mismatch",
                        string.Format("Protected style '<style={0}>' appears {1}x in en vs {2}x in zh_cn.", kv.Key, kv.Value, zhCnt),
                        en, zh);
                }
            }

            foreach (var kv in enStrict)
            {
                int zhCnt;
                zhStrict.TryGetValue(kv.Key, out zhCnt);
                if (zhCnt != kv.Value)
                {
                    AddIssue(issues, id, scope, tier, "error", "structural", "richtext_tag_mismatch",
                        string.Format("Tag '{0}' appears {1}x in en vs {2}x in zh_cn.", kv.Key, kv.Value, zhCnt),
                        en, zh);
                }
            }
            foreach (var kv in zhStrict)
            {
                if (!enStrict.ContainsKey(kv.Key))
                {
                    AddIssue(issues, id, scope, tier, "error", "structural", "richtext_tag_mismatch",
                        string.Format("Unexpected tag '{0}' ({1}x) in zh_cn.", kv.Key, kv.Value),
                        en, zh);
                }
            }

            // 3. If zh_cn mirrors the exact paired-tag sequence of en (e.g. upstream EN nesting quirks), allow it.
            if (ExtractPairedTagSequence(enParsed).SequenceEqual(ExtractPairedTagSequence(zhParsed)))
                return;

            // 4. Stack nesting validation on paired tags + nested <style=...> check in zh_cn
            var stack = new Stack<string>();
            var styleStack = new Stack<string>();
            foreach (var t in zhParsed)
            {
                if (t.IsSelfClosing) continue;
                if (!PairedRichTags.Contains(t.TagNameLower)) continue;

                if (!t.IsClose)
                {
                    if (t.TagNameLower == "style")
                    {
                        if (stack.Contains("color"))
                        {
                            AddIssue(issues, id, scope, tier, "error", "structural", "tag_nesting_error",
                                string.Format("Nested '{0}' inside '<color>' is not allowed in zh_cn.", t.Raw), en, zh);
                            return;
                        }
                        if (styleStack.Count > 0)
                        {
                            string outerStyle = styleStack.Peek();
                            string innerStyle = t.AttrValue ?? "";
                            if (styleStack.Count != 1 || !IsAllowedNestedStylePair(outerStyle, innerStyle))
                            {
                                AddIssue(issues, id, scope, tier, "error", "structural", "tag_nesting_error",
                                    string.Format("Nested style '{0}' inside '<style={1}>' is not allowed in zh_cn.", t.Raw, outerStyle),
                                    en, zh);
                                return;
                            }
                        }
                        styleStack.Push(t.AttrValue ?? "");
                    }
                    stack.Push(t.TagNameLower);
                }
                else
                {
                    if (stack.Count == 0)
                    {
                        AddIssue(issues, id, scope, tier, "error", "structural", "tag_nesting_error",
                            string.Format("Unexpected closing tag '</{0}>' in zh_cn.", t.TagNameLower), en, zh);
                        return;
                    }
                    string top = stack.Pop();
                    if (top != t.TagNameLower)
                    {
                        AddIssue(issues, id, scope, tier, "error", "structural", "tag_nesting_error",
                            string.Format("Mismatched closing tag '</{0}>', expected '</{1}>' in zh_cn.", t.TagNameLower, top), en, zh);
                        return;
                    }
                    if (top == "style" && styleStack.Count > 0)
                    {
                        styleStack.Pop();
                    }
                }
            }

            if (stack.Count > 0)
            {
                var unclosedCounts = new Dictionary<string, int>(StringComparer.Ordinal);
                foreach (var openTag in stack)
                {
                    int c;
                    unclosedCounts.TryGetValue(openTag, out c);
                    unclosedCounts[openTag] = c + 1;
                }
                foreach (var kv in unclosedCounts)
                {
                    int enUnclosed = Math.Max(0, CountUnclosedTagInSource(enParsed, kv.Key));
                    if (kv.Value > enUnclosed)
                    {
                        AddIssue(issues, id, scope, tier, "error", "structural", "tag_nesting_error",
                            string.Format("Unclosed rich-text tag '<{0}>' in zh_cn.", kv.Key), en, zh);
                        return;
                    }
                }
            }
        }

        static List<string> ExtractPairedTagSequence(List<ParsedRichTag> tags)
        {
            var seq = new List<string>();
            foreach (var t in tags)
            {
                if (t.IsSelfClosing) continue;
                if (PairedRichTags.Contains(t.TagNameLower))
                    seq.Add((t.IsClose ? "-" : "+") + t.TagNameLower);
            }
            return seq;
        }

        static int CountUnclosedTagInSource(List<ParsedRichTag> tags, string tagNameLower)
        {
            int balance = 0;
            foreach (var t in tags)
            {
                if (t.IsSelfClosing) continue;
                if (t.TagNameLower == tagNameLower)
                    balance += t.IsClose ? -1 : 1;
            }
            return balance;
        }

        static void CheckGenderTags(string zh, string id, string scope, string tier, string en, List<ValidationIssue> issues)
        {
            // Ignore TMP attribute tags ending in '%' such as <size=180%> or <width=50%>
            string scan = Regex.Replace(zh, @"<[a-zA-Z][a-zA-Z0-9_-]*=[^<>]*%>", "");
            int pos = 0;
            while (pos < scan.Length)
            {
                int openIdx = scan.IndexOf("<%g", pos, StringComparison.Ordinal);
                int closeIdx = scan.IndexOf("%>", pos, StringComparison.Ordinal);

                if (openIdx < 0 && closeIdx < 0) break;

                if (closeIdx >= 0 && (openIdx < 0 || closeIdx < openIdx))
                {
                    AddIssue(issues, id, scope, tier, "error", "structural", "gender_tag_syntax",
                        "Stray closing '%>' without opening '<%g' in zh_cn.", en, zh);
                    return;
                }

                if (closeIdx < 0)
                {
                    AddIssue(issues, id, scope, tier, "error", "structural", "gender_tag_syntax",
                        "Unclosed '<%g' gender tag in zh_cn.", en, zh);
                    return;
                }

                string segment = scan.Substring(openIdx, closeIdx - openIdx + 2);
                if (!GenderTagRegex.IsMatch(segment))
                {
                    AddIssue(issues, id, scope, tier, "error", "structural", "gender_tag_syntax",
                        "Malformed gender tag (expected '<%g male | female %>'): " + segment, en, zh);
                    return;
                }
                pos = closeIdx + 2;
            }
        }

        static void AddIssue(
            List<ValidationIssue> list,
            string id,
            string scope,
            string tier,
            string severity,
            string category,
            string rule,
            string detail,
            string en,
            string zh)
        {
            list.Add(new ValidationIssue
            {
                Id = id,
                Scope = scope,
                SourceTier = tier,
                Severity = severity,
                Category = category,
                Rule = rule,
                Detail = detail,
                En = en,
                ZhCn = zh
            });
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

                var zhForms = new List<string>();
                if (!string.IsNullOrWhiteSpace(t.ZhCn)) zhForms.Add(t.ZhCn.Trim());
                if (t.ZhCnAliases != null) zhForms.AddRange(t.ZhCnAliases.Where(a => !string.IsNullOrWhiteSpace(a)).Select(a => a.Trim()));
                zhForms = zhForms.Distinct(StringComparer.Ordinal).ToList();

                if (patterns.Count > 0 && zhForms.Count > 0)
                {
                    result.Add(new CompiledGlossary
                    {
                        Term = t,
                        EnPatterns = patterns,
                        AcceptedZhForms = zhForms
                    });
                }
            }
            return result;
        }

        static Dictionary<string, int> ExtractCounts(Regex rx, string s)
        {
            var dict = new Dictionary<string, int>(StringComparer.Ordinal);
            foreach (Match m in rx.Matches(s))
            {
                int c;
                dict.TryGetValue(m.Value, out c);
                dict[m.Value] = c + 1;
            }
            return dict;
        }
    }
}
