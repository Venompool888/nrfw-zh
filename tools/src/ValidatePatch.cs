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
    }

    public class ValidationIssue
    {
        [JsonProperty("id")] public string Id { get; set; }
        [JsonProperty("severity")] public string Severity { get; set; }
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
        static readonly Regex PlaceholderRegex = new Regex(@"(\{\d+(?::[^}]*)?\}|\{[^{}|]+\|[^{}|]+\}|%[sdif])", RegexOptions.Compiled);
        static readonly Regex RichTagRegex = new Regex(@"<[^>]+>", RegexOptions.Compiled);

        static int Main(string[] args)
        {
            string patchPath = null;
            string glossaryPath = null;
            string outReport = null;

            for (int i = 0; i < args.Length; i++)
            {
                if (args[i] == "--patch" && i + 1 < args.Length) patchPath = args[++i];
                else if (args[i] == "--glossary" && i + 1 < args.Length) glossaryPath = args[++i];
                else if (args[i] == "--out-report" && i + 1 < args.Length) outReport = args[++i];
            }

            if (string.IsNullOrEmpty(patchPath) || string.IsNullOrEmpty(outReport))
            {
                Console.Error.WriteLine("Usage: ValidatePatch.exe --patch <file.jsonl> --glossary <glossary.json> --out-report <report.json>");
                return 1;
            }

            var glossary = LoadGlossary(glossaryPath);
            var issues = new List<ValidationIssue>();
            int checkedCount = 0;

            using (var sr = new StreamReader(patchPath, Utf8NoBom))
            {
                string line;
                while ((line = sr.ReadLine()) != null)
                {
                    if (string.IsNullOrWhiteSpace(line)) continue;
                    var e = JsonConvert.DeserializeObject<PatchEntry>(line);
                    checkedCount++;

                    string en = e.En ?? "";
                    string zh = e.ZhCn ?? "";

                    if (string.IsNullOrWhiteSpace(en)) continue;

                    // 1. Empty / untranslated check
                    if (string.IsNullOrWhiteSpace(zh))
                    {
                        issues.Add(new ValidationIssue
                        {
                            Id = e.Id,
                            Severity = "error",
                            Rule = "empty_translation",
                            Detail = "zh_cn is empty while en is non-empty.",
                            En = en,
                            ZhCn = zh
                        });
                        continue;
                    }

                    // 2. Placeholder parity ({0}, {1}, %s, gender tags)
                    var enPh = ExtractSet(PlaceholderRegex, en);
                    var zhPh = ExtractSet(PlaceholderRegex, zh);
                    foreach (var ph in enPh)
                    {
                        if (!zhPh.Contains(ph))
                        {
                            issues.Add(new ValidationIssue
                            {
                                Id = e.Id,
                                Severity = "error",
                                Rule = "missing_placeholder",
                                Detail = "Missing placeholder in zh_cn: " + ph,
                                En = en,
                                ZhCn = zh
                            });
                        }
                    }
                    foreach (var ph in zhPh)
                    {
                        if (!enPh.Contains(ph))
                        {
                            issues.Add(new ValidationIssue
                            {
                                Id = e.Id,
                                Severity = "warning",
                                Rule = "extra_placeholder",
                                Detail = "Unexpected placeholder in zh_cn: " + ph,
                                En = en,
                                ZhCn = zh
                            });
                        }
                    }

                    // 3. Rich-text tag parity (<color=...>, </color>, <sprite=...>, etc.)
                    var enTags = ExtractCounts(RichTagRegex, en);
                    var zhTags = ExtractCounts(RichTagRegex, zh);
                    foreach (var kv in enTags)
                    {
                        int zhCnt;
                        zhTags.TryGetValue(kv.Key, out zhCnt);
                        if (zhCnt != kv.Value)
                        {
                            issues.Add(new ValidationIssue
                            {
                                Id = e.Id,
                                Severity = "error",
                                Rule = "richtext_tag_mismatch",
                                Detail = string.Format("Tag '{0}' appears {1}x in en vs {2}x in zh_cn.", kv.Key, kv.Value, zhCnt),
                                En = en,
                                ZhCn = zh
                            });
                        }
                    }

                    // 4. Glossary compliance
                    foreach (var cg in glossary)
                    {
                        if (cg.EnPatterns.Any(rx => rx.IsMatch(en)))
                        {
                            bool ok = cg.AcceptedZhForms.Any(f => zh.Contains(f));
                            if (!ok)
                            {
                                issues.Add(new ValidationIssue
                                {
                                    Id = e.Id,
                                    Severity = (cg.Term.Strict == true) ? "error" : "warning",
                                    Rule = "glossary_mismatch",
                                    Detail = string.Format("EN matches '{0}', expected one of [{1}] in zh_cn.",
                                        cg.Term.En, string.Join(", ", cg.AcceptedZhForms)),
                                    En = en,
                                    ZhCn = zh
                                });
                            }
                        }
                    }

                    // 5. Extreme length ratio warning
                    if (zh.Length > en.Length * 2.5 + 20)
                    {
                        issues.Add(new ValidationIssue
                        {
                            Id = e.Id,
                            Severity = "warning",
                            Rule = "length_ratio_high",
                            Detail = string.Format("zh_cn length ({0}) is unusually long vs en length ({1}).", zh.Length, en.Length),
                            En = en,
                            ZhCn = zh
                        });
                    }
                }
            }

            int errors = issues.Count(i => i.Severity == "error");
            int warnings = issues.Count(i => i.Severity == "warning");

            var report = new
            {
                validated_at_utc = DateTime.UtcNow.ToString("o"),
                patch_file = patchPath,
                checked_entries = checkedCount,
                error_count = errors,
                warning_count = warnings,
                issues = issues
            };

            string outDir = Path.GetDirectoryName(outReport);
            if (!string.IsNullOrEmpty(outDir)) Directory.CreateDirectory(outDir);
            File.WriteAllText(outReport, JsonConvert.SerializeObject(report, Formatting.Indented), Utf8NoBom);

            Console.WriteLine(string.Format(
                "Validation complete: checked={0}, errors={1}, warnings={2}",
                checkedCount, errors, warnings));

            return errors > 0 ? 2 : 0;
        }

        static List<CompiledGlossary> LoadGlossary(string path)
        {
            var result = new List<CompiledGlossary>();
            if (string.IsNullOrEmpty(path) || !File.Exists(path)) return result;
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

        static HashSet<string> ExtractSet(Regex rx, string s)
        {
            var set = new HashSet<string>(StringComparer.Ordinal);
            foreach (Match m in rx.Matches(s)) set.Add(m.Value);
            return set;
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
