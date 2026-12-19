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
        [JsonProperty("ref_en")] public string RefEn { get; set; }
        [JsonProperty("zh_cn")] public string ZhCn { get; set; }
        [JsonProperty("zh_tw")] public string ZhTw { get; set; }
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
        [JsonProperty("zh_tw")] public string ZhTw { get; set; }
        [JsonProperty("zh_tw_aliases")] public List<string> ZhTwAliases { get; set; }
        [JsonProperty("strict")] public bool? Strict { get; set; }
        [JsonProperty("lock_exact")] public bool LockExact { get; set; }
        [JsonProperty("lock_exact_tw")] public bool LockExactTw { get; set; }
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
        [JsonProperty("zh_cn", NullValueHandling = NullValueHandling.Ignore)] public string ZhCn { get; set; }
        [JsonProperty("zh_tw", NullValueHandling = NullValueHandling.Ignore)] public string ZhTw { get; set; }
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

        // Verified unambiguous Simplified-only characters (0 false positives across 12,198 official zh_tw strings).
        static readonly HashSet<char> SimplifiedOnlyChars = new HashSet<char>(
            "与专业丛东丝丢两严丧个临为丽举义乌乐乔习乡书买乱争亏亚产亩亲亵仅从仓仪们价众优会伟传伤伦伪伫佣侠侣侥侧俩债倾偿储儿兑兰关兴兹养兽内册写军农冲决况冻净凉减凑凛凤凭凯击凿则刚创删刽剂剐剑剥劝办务动励劲劳势勋匀匮区医华协单卖卢卧卫厅厉压厌厨厮参双变叙叠叶号叹叽吓吗听启呐呓呕呗员咙响哑哗哟唠唤啧啬啸喷喽嘘嘱嚣团园囱围国图圆场坏块坚坝坟坠垒垦垫埚堕墙壮声壳壶处备头夹夺奋奖奥妇妈妩娅娇孙学宁宝实宠审宫宽宾对寻导寿将尔尘尝尴尽层屉届属屡屿岁岂岗岚岛峡峦崭巅币帅师帜带帧帮庄庆库应庞废开异弃张弥弯弹强归当录彻径忆忏忧怀态怂怜总恋恳恼悦悬悯惊惧惨惩惫惭惯愤慑懒戏战户扑执扩扫扬扰抚抛抡抢护报担拟拢拥拦拨择挂挚挛挠挡挣挤挥捞损捡换捣据掳掷掺揽搁搅携摄摇摊撑撸攒敌敛数斓斩断无旧时昼显晋晓晕晖暂术机杀杂权杆条来极构枪枫枭栅栋栏树栖样桠档桥桦桨桩梦检楼横樱橱欢欧歼殁殇残殴毁毕毙气汇汉汤沟没沦沧泞泪泻泼泽泾洁洒浅浆浇浊测济浏浑浓涛涡润涩渊渍渎渐渔渗温湾湿溃溅滚滞满滥滩潜澜濒灭灯灵灾炉炖点炼炽烁烂烛烟烦烧烩烫烬热焕爱爷牵牺状犷犹狞独狭狮狰狱猎猡猪猫献玛环现珑琐琼瓮电画畅疗疠疡疮疯痉痒痫瘾癫皱盏盐监盖盗盘睁睐瞒矿码砖砺础硕确碍礼祷祸禀禅离秃秆种积称秽税稳穷窃窍窜窝窥竖竞笔笼筛筹签箩篮类粝粪粮紧纠红纤约级纨纪纫纯纰纱纳纵纷纸纹纺纽练组绅细织终绊绍绎经绑绒结绕绘给绚络绝绞统绣继绪续绯绰绳维绵绷绸综绽绿缀缄缅缓缕编缘缚缝缠缩缮缴网罗罚罢羁羡翘耸耻聋职联聪肃肠肤肮肾肿胀胁胆胜胧胫脉脑脓脚脱脸腻腾舱艰艳艺节芜芦苇苍苏苟苹茎茧荆荐荜荡荣荧荨荫药莱获萝营萦萧萨葱蓝蓟蕴藓虏虑虚虫虽蚀蛊蛮蜗蜡补衬袜袭装裤见观规觅视览觉觐触誉计订认讥讦讨让训议讯记讲讳讶许论讽设访诀证评诅识诈诉词译试诗诚话诞诠诡询该详语误诱诲说诵诶请诸诺读课谁调谅谈谊谋谍谎谐谑谓谕谚谛谜谢谣谦谧谨谬谱贝贞负贡财责贤败账货质贩贪贫贬购贯贱贴贵贸费贼贾赃资赋赌赎赏赐赔赖赘赚赛赞赠赢赶跃跄践踌踪蹒蹰躯车轨转轮软轰轴轻载较辅辆辈辉输辗辘辞辩辫边达迁过迈运还这进远违连迟迹适选逊递逻遗遥邓邮邻郑酝酱酿释鉴针钉钓钛钝钟钢钥钦钧钩钮钱钳钴钵钻铁铃铐铜铠铭铰铲银铸铺链铿销锁锄锅锈锋锐错锚锢锤锥锦锭键锯锵锹锻镀镇镌镐镖镜镣镰镶长门闪闭问闯闲间闷闸闹闻阀阁阅阈阔队阳阴阵阶际陆陈陨险隐隶难雳雾靓静韦韧韩韵页顶项顺顽顾顿颂预颅领颇颈颌频颖颗题颚颜额颠颤风飓飘飙飞饥饪饭饮饰饱饲饵饶饺饼饿馅馆馈馐马驭驯驰驱驳驴驶驻驼驾骂骄骇验骑骗骚骤髅魇鱼鲁鲈鲍鲎鲜鲤鲸鳇鳗鳞鳟鸟鸡鸢鸣鸦鸽鸿鹅鹏鹤鹫鹰麦黄齐齑齿龙龛龟"
        );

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
            string locale = "zh_cn";
            bool failOnLegacy = false;
            bool warnGlossary = false;

            for (int i = 0; i < args.Length; i++)
            {
                if (args[i] == "--patch" && i + 1 < args.Length) patchPath = args[++i];
                else if (args[i] == "--glossary" && i + 1 < args.Length) glossaryPath = args[++i];
                else if (args[i] == "--out-report" && i + 1 < args.Length) outReport = args[++i];
                else if (args[i] == "--locale" && i + 1 < args.Length) locale = (args[++i] ?? "zh_cn").Trim().ToLowerInvariant();
                else if (args[i] == "--fail-on-legacy") failOnLegacy = true;
                else if (args[i] == "--warn-glossary") warnGlossary = true;
            }

            if (locale != "zh_cn" && locale != "zh_tw")
            {
                Console.Error.WriteLine("Invalid --locale '" + locale + "'. Expected 'zh_cn' or 'zh_tw'.");
                return 1;
            }

            if (string.IsNullOrEmpty(patchPath) || string.IsNullOrEmpty(outReport))
            {
                Console.Error.WriteLine("Usage: ValidatePatch.exe --patch <file.jsonl> --glossary <glossary.json> --out-report <report.json> [--locale zh_cn|zh_tw] [--fail-on-legacy] [--warn-glossary]");
                return 1;
            }

            bool isTw = locale == "zh_tw";
            var glossary = LoadGlossary(glossaryPath, isTw);
            var lockedLabels = glossary
                .Where(g => isTw ? g.Term.LockExactTw : g.Term.LockExact)
                .ToDictionary(
                    g => g.Term.En.Trim(),
                    g => (isTw ? g.Term.ZhTw : g.Term.ZhCn).Trim(),
                    StringComparer.OrdinalIgnoreCase);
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
                    string zh = (isTw ? e.ZhTw : e.ZhCn) ?? "";
                    string tier = string.IsNullOrWhiteSpace(e.SourceTier) ? "new" : e.SourceTier;
                    // A locked label is a current decision, even in an older cached auto-match.
                    string lockedZh;
                    bool locked = lockedLabels.TryGetValue(en.Trim(), out lockedZh);
                    string scope = !locked && LegacyTiers.Contains(tier) ? "legacy_baseline" : "new_translation";
                    var targetList = scope == "legacy_baseline" ? legacyIssues : newIssues;

                    if (string.IsNullOrWhiteSpace(en))
                    {
                        if (tier == "hidden_item_backfill")
                        {
                            string refEn = e.RefEn ?? "";
                            if (string.IsNullOrWhiteSpace(zh))
                            {
                                AddIssue(targetList, e.Id, scope, tier, "error", "structural", "empty_translation",
                                    locale + " is empty for hidden_item_backfill entry.", refEn, zh, locale);
                                continue;
                            }
                            if (!string.IsNullOrWhiteSpace(refEn))
                            {
                                CheckMultisetParity(FormatPlaceholderRegex, refEn, zh, "placeholder", e.Id, scope, tier, refEn, zh, locale, targetList);
                                CheckMultisetParity(BracketMacroRegex, refEn, zh, "macro", e.Id, scope, tier, refEn, zh, locale, targetList);
                                CheckBracketStyleBalance(zh, e.Id, scope, tier, refEn, locale, targetList);
                                CheckRichTags(refEn, zh, e.Id, scope, tier, locale, targetList);
                                CheckGenderTags(zh, e.Id, scope, tier, refEn, locale, targetList);
                                if (isTw)
                                {
                                    CheckSimplifiedResidue(zh, e.Id, scope, tier, refEn, locale, targetList);
                                }
                                string refLockedZh;
                                if (lockedLabels.TryGetValue(refEn.Trim(), out refLockedZh))
                                {
                                    if (zh.Trim() != refLockedZh)
                                        AddIssue(targetList, e.Id, scope, tier, warnGlossary ? "warning" : "error",
                                            "glossary", "locked_label_mismatch", "Expected exact label: " + refLockedZh, refEn, zh, locale);
                                }
                                else
                                {
                                    foreach (var cg in glossary)
                                    {
                                        if (cg.EnPatterns.Any(rx => rx.IsMatch(refEn)))
                                        {
                                            bool ok = cg.AcceptedZhForms.Any(f => zh.Contains(f));
                                            if (!ok)
                                            {
                                                string sev = (cg.Term.Strict == true && !warnGlossary) ? "error" : "warning";
                                                AddIssue(targetList, e.Id, scope, tier, sev, "glossary", "glossary_mismatch",
                                                    string.Format("ref_en matches '{0}', expected one of [{1}] in {2}.",
                                                        cg.Term.En, string.Join(", ", cg.AcceptedZhForms), locale),
                                                    refEn, zh, locale);
                                            }
                                        }
                                    }
                                }
                            }
                            else
                            {
                                CheckBracketStyleBalance(zh, e.Id, scope, tier, en, locale, targetList);
                                CheckRichTags("", zh, e.Id, scope, tier, locale, targetList);
                                CheckGenderTags(zh, e.Id, scope, tier, en, locale, targetList);
                                if (isTw)
                                {
                                    CheckSimplifiedResidue(zh, e.Id, scope, tier, en, locale, targetList);
                                }
                            }
                        }
                        continue;
                    }

                    // 1. Empty / untranslated check
                    if (string.IsNullOrWhiteSpace(zh))
                    {
                        AddIssue(targetList, e.Id, scope, tier, "error", "structural", "empty_translation",
                            locale + " is empty while en is non-empty.", en, zh, locale);
                        continue;
                    }

                    // 2. Format placeholder multiset parity ({0}, {0:0.0}, %s, etc.)
                    CheckMultisetParity(FormatPlaceholderRegex, en, zh, "placeholder", e.Id, scope, tier, en, zh, locale, targetList);

                    // 3. Bracket macro multiset parity + [!s...]/[/s] balance ([action_dodge], [interact], [StatDamage], [!sPlague], [/s])
                    CheckMultisetParity(BracketMacroRegex, en, zh, "macro", e.Id, scope, tier, en, zh, locale, targetList);
                    CheckBracketStyleBalance(zh, e.Id, scope, tier, en, locale, targetList);

                    // 4. Rich-text tag count parity + stack nesting validation (ignoring <%g ... %>)
                    CheckRichTags(en, zh, e.Id, scope, tier, locale, targetList);

                    // 5. Gender tag syntax check (<%g male | female %>)
                    CheckGenderTags(zh, e.Id, scope, tier, en, locale, targetList);

                    // 5b. Simplified-only character residue check for zh_tw
                    if (isTw)
                    {
                        CheckSimplifiedResidue(zh, e.Id, scope, tier, en, locale, targetList);
                    }

                    // 6. Glossary compliance
                    if (locked)
                    {
                        if (zh.Trim() != lockedZh)
                            AddIssue(targetList, e.Id, scope, tier, warnGlossary ? "warning" : "error",
                                "glossary", "locked_label_mismatch", "Expected exact label: " + lockedZh, en, zh, locale);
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
                                    string.Format("EN matches '{0}', expected one of [{1}] in {2}.",
                                        cg.Term.En, string.Join(", ", cg.AcceptedZhForms), locale),
                                    en, zh, locale);
                            }
                        }
                    }

                    // 7. Extreme length ratio warning
                    if (zh.Length > en.Length * 2.5 + 20)
                    {
                        AddIssue(targetList, e.Id, scope, tier, "warning", "style", "length_ratio_high",
                            string.Format("{0} length ({1}) is unusually long vs en length ({2}).", locale, zh.Length, en.Length),
                            en, zh, locale);
                    }
                }
            }

            int newStructErrors = newIssues.Count(i => i.Severity == "error" && i.Category == "structural");
            int newGlossaryErrors = newIssues.Count(i => i.Severity == "error" && i.Category == "glossary");
            int newSimplifiedErrors = newIssues.Count(i => i.Severity == "error" && i.Rule == "simplified_char_residue");
            int newTotalErrors = newIssues.Count(i => i.Severity == "error");
            int newWarnings = newIssues.Count(i => i.Severity == "warning");

            int legacyErrors = legacyIssues.Count(i => i.Severity == "error");
            int legacyWarnings = legacyIssues.Count(i => i.Severity == "warning");

            var report = new
            {
                validated_at_utc = DateTime.UtcNow.ToString("o"),
                locale = locale,
                patch_file = patchPath,
                checked_entries = checkedCount,
                new_translation_error_count = newTotalErrors,
                new_structural_error_count = newStructErrors,
                new_glossary_error_count = newGlossaryErrors,
                new_simplified_residue_error_count = newSimplifiedErrors,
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
                "Validation complete ({0}): checked={1} | new_errors={2} (structural={3}, glossary={4}, simplified_residue={5}), new_warnings={6} | legacy_errors={7}, legacy_warnings={8}",
                locale, checkedCount, newTotalErrors, newStructErrors, newGlossaryErrors, newSimplifiedErrors, newWarnings, legacyErrors, legacyWarnings));

            bool shouldFail = newStructErrors > 0 || newSimplifiedErrors > 0 || (!warnGlossary && newGlossaryErrors > 0) || (failOnLegacy && legacyErrors > 0);
            return shouldFail ? 2 : 0;
        }

        static void CheckSimplifiedResidue(string zh, string id, string scope, string tier, string en, string locale, List<ValidationIssue> issues)
        {
            var found = new List<char>();
            var seen = new HashSet<char>();
            foreach (char ch in zh)
            {
                if (SimplifiedOnlyChars.Contains(ch) && seen.Add(ch))
                {
                    found.Add(ch);
                }
            }
            if (found.Count > 0)
            {
                AddIssue(issues, id, scope, tier, "error", "orthography", "simplified_char_residue",
                    string.Format("Simplified-only character(s) found in {0}: {1}", locale, new string(found.ToArray())),
                    en, zh, locale);
            }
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
            string locale,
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
                        string.Format("{0} '{1}' appears {2}x in en vs {3}x in {4}.", label, kv.Key, kv.Value, zhCnt, locale),
                        rawEn, rawZh, locale);
                }
                else if (zhCnt > kv.Value)
                {
                    AddIssue(issues, id, scope, tier, "error", "structural", "extra_" + label,
                        string.Format("{0} '{1}' appears {2}x in en vs {3}x in {4}.", label, kv.Key, kv.Value, zhCnt, locale),
                        rawEn, rawZh, locale);
                }
            }

            foreach (var kv in zhCounts)
            {
                if (!enCounts.ContainsKey(kv.Key))
                {
                    AddIssue(issues, id, scope, tier, "error", "structural", "extra_" + label,
                        string.Format("Unexpected {0} '{1}' ({2}x) in {3}.", label, kv.Key, kv.Value, locale),
                        rawEn, rawZh, locale);
                }
            }
        }

        static void CheckBracketStyleBalance(string zh, string id, string scope, string tier, string en, string locale, List<ValidationIssue> issues)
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
                            "Unmatched closing [/s] in " + locale + ".", en, zh, locale);
                        return;
                    }
                }
            }
            if (depth != 0)
            {
                AddIssue(issues, id, scope, tier, "error", "structural", "macro_nesting_error",
                    string.Format("Unclosed [!s...] style macro in {0} (depth={1}).", locale, depth), en, zh, locale);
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

        static void CheckRichTags(string en, string zh, string id, string scope, string tier, string locale, List<ValidationIssue> issues)
        {
            var enParsed = ParseRichTags(en);
            var zhParsed = ParseRichTags(zh);
            bool isLegacy = scope == "legacy_baseline";
            var enRawSet = new HashSet<string>(enParsed.Select(t => t.Raw), StringComparer.Ordinal);

            // 1. Validate <style=...> and <color=...> syntax/whitelist in target locale
            foreach (var t in zhParsed)
            {
                if (t.IsClose) continue;
                if (t.TagNameLower == "style")
                {
                    if (string.IsNullOrEmpty(t.AttrValue))
                    {
                        AddIssue(issues, id, scope, tier, "error", "structural", "invalid_style_tag",
                            string.Format("Malformed style tag '{0}' in {1}.", t.Raw, locale), en, zh, locale);
                    }
                    else if (t.HasQuotes)
                    {
                        if (!isLegacy || !enRawSet.Contains(t.Raw))
                        {
                            AddIssue(issues, id, scope, tier, "error", "structural", "invalid_style_tag",
                                string.Format("Quoted style tag '{0}' is invalid in {1}; use unquoted canonical style name.", t.Raw, locale),
                                en, zh, locale);
                        }
                    }
                    else if (!ValidStyleNames.Contains(t.AttrValue))
                    {
                        if (t.CanonicalStyle != null)
                        {
                            if (!isLegacy || !enRawSet.Contains(t.Raw))
                            {
                                AddIssue(issues, id, scope, tier, "error", "structural", "invalid_style_tag",
                                    string.Format("Non-canonical style casing '{0}' in {1}; use '<style={2}>'.", t.Raw, locale, t.CanonicalStyle),
                                    en, zh, locale);
                            }
                        }
                        else if (!isLegacy || !enRawSet.Contains(t.Raw))
                        {
                            AddIssue(issues, id, scope, tier, "error", "structural", "invalid_style_tag",
                                string.Format("Unknown TMP_StyleSheet style '{0}' in {1}.", t.Raw, locale), en, zh, locale);
                        }
                    }
                }
                else if (t.TagNameLower == "color")
                {
                    if (string.IsNullOrEmpty(t.AttrValue))
                    {
                        AddIssue(issues, id, scope, tier, "error", "structural", "invalid_color_tag",
                            string.Format("Malformed color tag '{0}' in {1}.", t.Raw, locale), en, zh, locale);
                    }
                    else if (!HexColorValueRegex.IsMatch(t.AttrValue) && !enRawSet.Contains(t.Raw))
                    {
                        AddIssue(issues, id, scope, tier, "error", "structural", "invalid_color_tag",
                            string.Format("Invalid or unlisted color tag '{0}' in {1} (expected <color=#RRGGBB> or matching EN).", t.Raw, locale),
                            en, zh, locale);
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
                        string.Format("Protected style '<style={0}>' appears {1}x in en vs {2}x in {3}.", kv.Key, kv.Value, zhCnt, locale),
                        en, zh, locale);
                }
            }

            foreach (var kv in enStrict)
            {
                int zhCnt;
                zhStrict.TryGetValue(kv.Key, out zhCnt);
                if (zhCnt != kv.Value)
                {
                    AddIssue(issues, id, scope, tier, "error", "structural", "richtext_tag_mismatch",
                        string.Format("Tag '{0}' appears {1}x in en vs {2}x in {3}.", kv.Key, kv.Value, zhCnt, locale),
                        en, zh, locale);
                }
            }
            foreach (var kv in zhStrict)
            {
                if (!enStrict.ContainsKey(kv.Key))
                {
                    AddIssue(issues, id, scope, tier, "error", "structural", "richtext_tag_mismatch",
                        string.Format("Unexpected tag '{0}' ({1}x) in {2}.", kv.Key, kv.Value, locale),
                        en, zh, locale);
                }
            }

            // 3. If target mirrors the exact paired-tag sequence of en (e.g. upstream EN nesting quirks), allow it.
            if (ExtractPairedTagSequence(enParsed).SequenceEqual(ExtractPairedTagSequence(zhParsed)))
                return;

            // 4. Stack nesting validation on paired tags + nested <style=...> check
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
                                string.Format("Nested '{0}' inside '<color>' is not allowed in {1}.", t.Raw, locale), en, zh, locale);
                            return;
                        }
                        if (styleStack.Count > 0)
                        {
                            string outerStyle = styleStack.Peek();
                            string innerStyle = t.AttrValue ?? "";
                            if (styleStack.Count != 1 || !IsAllowedNestedStylePair(outerStyle, innerStyle))
                            {
                                AddIssue(issues, id, scope, tier, "error", "structural", "tag_nesting_error",
                                    string.Format("Nested style '{0}' inside '<style={1}>' is not allowed in {2}.", t.Raw, outerStyle, locale),
                                    en, zh, locale);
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
                            string.Format("Unexpected closing tag '</{0}>' in {1}.", t.TagNameLower, locale), en, zh, locale);
                        return;
                    }
                    string top = stack.Pop();
                    if (top != t.TagNameLower)
                    {
                        AddIssue(issues, id, scope, tier, "error", "structural", "tag_nesting_error",
                            string.Format("Mismatched closing tag '</{0}>', expected '</{1}>' in {2}.", t.TagNameLower, top, locale), en, zh, locale);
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
                            string.Format("Unclosed rich-text tag '<{0}>' in {1}.", kv.Key, locale), en, zh, locale);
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

        static void CheckGenderTags(string zh, string id, string scope, string tier, string en, string locale, List<ValidationIssue> issues)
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
                        "Stray closing '%>' without opening '<%g' in " + locale + ".", en, zh, locale);
                    return;
                }

                if (closeIdx < 0)
                {
                    AddIssue(issues, id, scope, tier, "error", "structural", "gender_tag_syntax",
                        "Unclosed '<%g' gender tag in " + locale + ".", en, zh, locale);
                    return;
                }

                string segment = scan.Substring(openIdx, closeIdx - openIdx + 2);
                if (!GenderTagRegex.IsMatch(segment))
                {
                    AddIssue(issues, id, scope, tier, "error", "structural", "gender_tag_syntax",
                        "Malformed gender tag (expected '<%g male | female %>'): " + segment, en, zh, locale);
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
            string zh,
            string locale)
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
                ZhCn = locale == "zh_tw" ? null : zh,
                ZhTw = locale == "zh_tw" ? zh : null
            });
        }

        static List<CompiledGlossary> LoadGlossary(string path, bool isTw)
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
                if (isTw)
                {
                    if (string.IsNullOrWhiteSpace(t.ZhTw)) continue;
                    zhForms.Add(t.ZhTw.Trim());
                    if (t.ZhTwAliases != null) zhForms.AddRange(t.ZhTwAliases.Where(a => !string.IsNullOrWhiteSpace(a)).Select(a => a.Trim()));
                }
                else
                {
                    if (!string.IsNullOrWhiteSpace(t.ZhCn)) zhForms.Add(t.ZhCn.Trim());
                    if (t.ZhCnAliases != null) zhForms.AddRange(t.ZhCnAliases.Where(a => !string.IsNullOrWhiteSpace(a)).Select(a => a.Trim()));
                }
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
