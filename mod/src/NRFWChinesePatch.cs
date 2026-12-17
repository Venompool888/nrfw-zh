using System;
using System.Collections.Generic;
using System.IO;
using System.Reflection;
using System.Text;
using System.Text.RegularExpressions;
using HarmonyLib;
using MelonLoader;
using MelonLoader.Utils;
using Newtonsoft.Json;

[assembly: MelonInfo(typeof(NRFWChinesePatch.ChinesePatchMod), "NRFWChinesePatch", "1.1.0", "NRFW_ZH")]

namespace NRFWChinesePatch
{
    public class RuntimePatchPayload
    {
        [JsonProperty("schema_version")] public int SchemaVersion { get; set; }
        [JsonProperty("entry_count")] public int EntryCount { get; set; }
        [JsonProperty("by_id")] public Dictionary<string, string> ById { get; set; }
        [JsonProperty("by_en")] public Dictionary<string, string> ByEn { get; set; }
        [JsonProperty("untranslated_ids")] public List<string> UntranslatedIds { get; set; }
        [JsonProperty("text_assets")] public Dictionary<string, string> TextAssets { get; set; }
    }

    public class UntranslatedLogRecord
    {
        [JsonProperty("ts")] public string Timestamp { get; set; }
        [JsonProperty("kind")] public string Kind { get; set; }
        [JsonProperty("id")] public string Id { get; set; }
        [JsonProperty("asset_name")] public string AssetName { get; set; }
        [JsonProperty("en")] public string En { get; set; }
    }

    public class ChinesePatchMod : MelonMod
    {
        internal static ChinesePatchMod Instance;
        static readonly UTF8Encoding Utf8NoBom = new UTF8Encoding(false);
        static readonly Regex GenderTagRegex = new Regex(@"<%g\s*([^|>]*?)\s*\|\s*([^>]*?)\s*%>", RegexOptions.Compiled);

        internal MelonPreferences_Category PrefCategory;
        internal MelonPreferences_Entry<bool> PrefEnabled;
        internal MelonPreferences_Entry<bool> PrefForceCjkFont;
        internal MelonPreferences_Entry<bool> PrefLogUntranslated;
        internal MelonPreferences_Entry<bool> PrefStrictIdMatching;
        internal MelonPreferences_Entry<bool> PrefHookGetLocalizedTextFallback;
        internal MelonPreferences_Entry<string> PrefPatchFilePath;
        internal MelonPreferences_Entry<string> PrefFallbackFontPath;

        internal Dictionary<string, string> ById = new Dictionary<string, string>(StringComparer.Ordinal);
        internal Dictionary<string, string> ByEn = new Dictionary<string, string>(StringComparer.Ordinal);
        internal HashSet<string> UntranslatedIds = new HashSet<string>(StringComparer.Ordinal);
        internal Dictionary<string, string> TextAssets = new Dictionary<string, string>(StringComparer.Ordinal);

        readonly HashSet<string> _loggedUntranslated = new HashSet<string>(StringComparer.Ordinal);
        readonly HashSet<string> _loggedErrors = new HashSet<string>(StringComparer.Ordinal);
        readonly object _logLock = new object();
        string _untranslatedLogPath;
        bool _fallbackFontInjected;
        object _injectedFontAsset;

        long _hitsById;
        long _hitsByEn;
        long _skippedUntranslatedId;
        long _misses;

        static MethodInfo _getKeyDownMethod;
        static bool _inputResolved;

        static PropertyInfo _unityObjectNameProp;
        static MethodInfo _dontDestroyOnLoadMethod;
        static PropertyInfo _lmIdProp;
        static PropertyInfo _lmEnglishProp;
        static Type _languageType;
        static PropertyInfo _sfPreferredLangProp;
        static PropertyInfo _mflSimplifiedChineseProp;
        static PropertyInfo _mflTmpTextProp;
        static PropertyInfo _tmpTextFontProp;

        public override void OnInitializeMelon()
        {
            Instance = this;

            string userDataSub = Path.Combine(MelonEnvironment.UserDataDirectory, "NRFWChinesePatch");
            Directory.CreateDirectory(userDataSub);
            _untranslatedLogPath = Path.Combine(userDataSub, "untranslated_runtime.log");

            PrefCategory = MelonPreferences.CreateCategory("NRFWChinesePatch", "NRFW Chinese Patch");
            PrefEnabled = PrefCategory.CreateEntry("Enabled", true, "Enable Chinese Patch");
            PrefForceCjkFont = PrefCategory.CreateEntry("ForceCjkFont", true, "Force Simplified Chinese Font Fallback");
            PrefLogUntranslated = PrefCategory.CreateEntry("LogUntranslated", true, "Log Untranslated Runtime Strings");
            PrefStrictIdMatching = PrefCategory.CreateEntry("StrictIdMatching", true, "Block English Fallback When Message Has Id");
            PrefHookGetLocalizedTextFallback = PrefCategory.CreateEntry("HookGetLocalizedTextFallback", false, "Hook GetLocalizedText as Fallback (if GetLocalizedRawText inlined)");
            PrefPatchFilePath = PrefCategory.CreateEntry("PatchFilePath", Path.Combine(userDataSub, "runtime_patch.json"), "Runtime Patch JSON Path");
            PrefFallbackFontPath = PrefCategory.CreateEntry("FallbackFontPath", Path.Combine(userDataSub, "fonts", "NotoSerifSC-Regular.otf"), "Fallback OTF/TTF Font Path");

            ResolveReflectionHandles();
            LoadPatchData();
            LoadExistingUntranslatedKeys();
            ApplyHarmonyPatches();

            LoggerInstance.Msg("NRFWChinesePatch v1.1.0 initialized. F9: hot-reload + stats, F10: toggle untranslated catcher.");
        }

        void ResolveReflectionHandles()
        {
            Type unityObjType = AccessTools.TypeByName("UnityEngine.Object");
            if (unityObjType != null)
            {
                _unityObjectNameProp = unityObjType.GetProperty("name", BindingFlags.Instance | BindingFlags.Public);
                _dontDestroyOnLoadMethod = unityObjType.GetMethod("DontDestroyOnLoad", BindingFlags.Static | BindingFlags.Public, null, new Type[] { unityObjType }, null);
            }

            _languageType = AccessTools.TypeByName("Il2CppMoon.Forsaken.Language");

            Type lmType = AccessTools.TypeByName("Il2CppMoon.Forsaken.LocalizedMessage");
            if (lmType != null)
            {
                _lmIdProp = lmType.GetProperty("Id", BindingFlags.Instance | BindingFlags.Public);
                _lmEnglishProp = lmType.GetProperty("English", BindingFlags.Instance | BindingFlags.Public);
            }

            Type sfType = AccessTools.TypeByName("Il2CppMoon.Forsaken.SettingsFonts");
            if (sfType != null)
            {
                _sfPreferredLangProp = sfType.GetProperty("m_preferredLanguage", BindingFlags.Instance | BindingFlags.Public | BindingFlags.NonPublic);
            }

            Type mflType = AccessTools.TypeByName("Il2CppMoon.Forsaken.MaterialFromLanguage");
            if (mflType != null)
            {
                _mflSimplifiedChineseProp = mflType.GetProperty("SimplifiedChinese", BindingFlags.Instance | BindingFlags.Public);
                _mflTmpTextProp = mflType.GetProperty("TMPTextComponent", BindingFlags.Instance | BindingFlags.Public);
            }

            Type tmpTextType = AccessTools.TypeByName("Il2CppTMPro.TMP_Text");
            if (tmpTextType != null)
            {
                _tmpTextFontProp = tmpTextType.GetProperty("font", BindingFlags.Instance | BindingFlags.Public);
            }
        }

        static bool IsKeyDown(string keyName)
        {
            if (!_inputResolved)
            {
                _inputResolved = true;
                Type inputType = AccessTools.TypeByName("UnityEngine.Input");
                if (inputType != null)
                {
                    _getKeyDownMethod = inputType.GetMethod("GetKeyDown", BindingFlags.Static | BindingFlags.Public, null, new Type[] { typeof(string) }, null);
                }
            }
            if (_getKeyDownMethod == null) return false;
            try
            {
                object res = _getKeyDownMethod.Invoke(null, new object[] { keyName });
                return res is bool && (bool)res;
            }
            catch
            {
                return false;
            }
        }

        static string SafeUnityName(object obj)
        {
            if (obj == null || _unityObjectNameProp == null) return "";
            try { return _unityObjectNameProp.GetValue(obj, null) as string ?? ""; }
            catch { return ""; }
        }

        static void SafeSetUnityName(object obj, string name)
        {
            if (obj == null || _unityObjectNameProp == null) return;
            try { _unityObjectNameProp.SetValue(obj, name, null); }
            catch { }
        }

        static void SafeDontDestroyOnLoad(object obj)
        {
            if (obj == null || _dontDestroyOnLoadMethod == null) return;
            try { _dontDestroyOnLoadMethod.Invoke(null, new object[] { obj }); }
            catch { }
        }

        static string SafePropString(object obj, PropertyInfo prop)
        {
            if (obj == null || prop == null) return "";
            try { return prop.GetValue(obj, null) as string ?? ""; }
            catch { return ""; }
        }

        public override void OnUpdate()
        {
            if (IsKeyDown("f9"))
            {
                LoadPatchData();
                LoggerInstance.Msg(string.Format(
                    "[HotReload F9] by_id={0}, by_en={1}, untranslated_ids={2}, text_assets={3} | session hits: id={4}, en={5}, skipped_id={6}, misses={7}",
                    ById.Count, ByEn.Count, UntranslatedIds.Count, TextAssets.Count,
                    _hitsById, _hitsByEn, _skippedUntranslatedId, _misses));
            }
            if (IsKeyDown("f10"))
            {
                PrefLogUntranslated.Value = !PrefLogUntranslated.Value;
                PrefCategory.SaveToFile(false);
                LoggerInstance.Msg("[F10] LogUntranslated = " + PrefLogUntranslated.Value);
            }
        }

        public override void OnSceneWasLoaded(int buildIndex, string sceneName)
        {
            if (!PrefForceCjkFont.Value || _fallbackFontInjected) return;
            EnsureFallbackFontInjected();
        }

        internal void LoadPatchData()
        {
            string path = ResolveUserDataPath(PrefPatchFilePath.Value);
            if (!File.Exists(path))
            {
                LoggerInstance.Warning("runtime_patch.json not found at: " + path + " (keeping existing dictionaries if any)");
                return;
            }

            try
            {
                string json = File.ReadAllText(path, Utf8NoBom);
                var payload = JsonConvert.DeserializeObject<RuntimePatchPayload>(json);
                if (payload == null)
                {
                    LoggerInstance.Warning("runtime_patch.json deserialized to null, keeping previous dictionaries.");
                    return;
                }

                var newById = new Dictionary<string, string>(StringComparer.Ordinal);
                var newByEn = new Dictionary<string, string>(StringComparer.Ordinal);
                var newUntranslatedIds = new HashSet<string>(StringComparer.Ordinal);
                var newTextAssets = new Dictionary<string, string>(StringComparer.Ordinal);

                if (payload.ById != null)
                {
                    foreach (var kv in payload.ById) newById[kv.Key] = kv.Value;
                }
                if (payload.ByEn != null)
                {
                    foreach (var kv in payload.ByEn) newByEn[kv.Key] = kv.Value;
                }
                if (payload.UntranslatedIds != null)
                {
                    foreach (var uid in payload.UntranslatedIds)
                    {
                        if (!string.IsNullOrEmpty(uid)) newUntranslatedIds.Add(uid);
                    }
                }
                if (payload.TextAssets != null)
                {
                    foreach (var kv in payload.TextAssets) newTextAssets[kv.Key] = kv.Value;
                }

                ById = newById;
                ByEn = newByEn;
                UntranslatedIds = newUntranslatedIds;
                TextAssets = newTextAssets;

                LoggerInstance.Msg(string.Format(
                    "Loaded runtime_patch.json (v{0}): by_id={1}, by_en={2}, untranslated_ids={3}, text_assets={4}",
                    payload.SchemaVersion, ById.Count, ByEn.Count, UntranslatedIds.Count, TextAssets.Count));
            }
            catch (Exception ex)
            {
                LoggerInstance.Error("Failed to load runtime_patch.json (keeping previous dictionaries): " + ex.Message);
            }
        }

        string ResolveUserDataPath(string rawPath)
        {
            if (string.IsNullOrEmpty(rawPath)) return "";
            if (Path.IsPathRooted(rawPath)) return rawPath;
            return Path.Combine(MelonEnvironment.GameRootDirectory, rawPath);
        }

        void LoadExistingUntranslatedKeys()
        {
            if (!File.Exists(_untranslatedLogPath)) return;
            try
            {
                string[] lines = File.ReadAllLines(_untranslatedLogPath, Utf8NoBom);
                foreach (string line in lines)
                {
                    if (string.IsNullOrWhiteSpace(line)) continue;
                    var rec = JsonConvert.DeserializeObject<UntranslatedLogRecord>(line);
                    if (rec != null)
                    {
                        _loggedUntranslated.Add((rec.Kind ?? "") + "\u0001" + (rec.Id ?? "") + "\u0001" + (rec.En ?? ""));
                    }
                }
            }
            catch
            {
            }
        }

        internal void LogUntranslatedIfNeeded(string kind, string id, string assetName, string en)
        {
            if (!PrefLogUntranslated.Value) return;
            if (string.IsNullOrWhiteSpace(en) && string.IsNullOrWhiteSpace(id)) return;

            string dedupeKey = (kind ?? "") + "\u0001" + (id ?? "") + "\u0001" + (en ?? "");
            lock (_logLock)
            {
                if (!_loggedUntranslated.Add(dedupeKey)) return;
                try
                {
                    var rec = new UntranslatedLogRecord
                    {
                        Timestamp = DateTime.UtcNow.ToString("o"),
                        Kind = kind,
                        Id = id ?? "",
                        AssetName = assetName ?? "",
                        En = en ?? ""
                    };
                    File.AppendAllText(_untranslatedLogPath, JsonConvert.SerializeObject(rec) + Environment.NewLine, Utf8NoBom);
                }
                catch
                {
                }
            }
        }

        internal void LogErrorOnce(string key, Exception ex)
        {
            lock (_logLock)
            {
                if (_loggedErrors.Add(key))
                    LoggerInstance.Warning(string.Format("[{0}] {1}", key, ex.Message));
            }
        }

        internal bool TryLookupLocalizedMessage(object msg, out string translated)
        {
            translated = null;
            if (!PrefEnabled.Value || msg == null) return false;

            string id = SafePropString(msg, _lmIdProp);
            if (!string.IsNullOrEmpty(id))
            {
                if (ById.TryGetValue(id, out translated) && !string.IsNullOrEmpty(translated))
                {
                    _hitsById++;
                    return true;
                }

                // Explicit untranslated ID list or strict ID mode: NEVER fall back to ByEn
                if (PrefStrictIdMatching.Value || UntranslatedIds.Contains(id))
                {
                    _skippedUntranslatedId++;
                    LogUntranslatedIfNeeded("LocalizedMessage", id, SafeUnityName(msg), SafePropString(msg, _lmEnglishProp));
                    return false;
                }
            }

            string en = SafePropString(msg, _lmEnglishProp);
            if (!string.IsNullOrEmpty(en) && ByEn.TryGetValue(en, out translated) && !string.IsNullOrEmpty(translated))
            {
                _hitsByEn++;
                return true;
            }

            _misses++;
            LogUntranslatedIfNeeded("LocalizedMessage", id, SafeUnityName(msg), en);
            return false;
        }

        internal static string ResolveGenderTags(string raw, object heroGenderObj)
        {
            if (string.IsNullOrEmpty(raw) || raw.IndexOf("<%g", StringComparison.Ordinal) < 0)
                return raw;

            bool isFemale = false;
            if (heroGenderObj != null)
            {
                string gs = heroGenderObj.ToString();
                if (gs.IndexOf("Female", StringComparison.OrdinalIgnoreCase) >= 0 || gs == "1")
                    isFemale = true;
            }

            return GenderTagRegex.Replace(raw, delegate(Match m)
            {
                return isFemale ? m.Groups[2].Value : m.Groups[1].Value;
            });
        }

        void ApplyHarmonyPatches()
        {
            Type lmType = AccessTools.TypeByName("Il2CppMoon.Forsaken.LocalizedMessage");
            Type lmeType = AccessTools.TypeByName("Il2CppMoon.Forsaken.LocalizedMessageExtensions");
            Type ltaType = AccessTools.TypeByName("Il2CppMoon.Forsaken.LocalizedTextAsset");
            Type sfType = AccessTools.TypeByName("Il2CppMoon.Forsaken.SettingsFonts");
            Type mflType = AccessTools.TypeByName("Il2CppMoon.Forsaken.MaterialFromLanguage");
            Type genderType = AccessTools.TypeByName("Il2CppQuantum.HeroGender");

            if (lmType != null && _languageType != null)
            {
                TryPatch(
                    lmType,
                    "Moon_Forsaken_ILocalizedMessage_GetLocalizedRawText",
                    new Type[] { _languageType },
                    typeof(ChinesePatchMod).GetMethod("Prefix_LocalizedMessage_GetLocalizedRawText", BindingFlags.Static | BindingFlags.NonPublic),
                    null);

                if (PrefHookGetLocalizedTextFallback.Value && genderType != null)
                {
                    TryPatch(
                        lmType,
                        "Moon_Forsaken_ILocalizedMessage_GetLocalizedText",
                        new Type[] { _languageType, genderType, typeof(string) },
                        typeof(ChinesePatchMod).GetMethod("Prefix_LocalizedMessage_GetLocalizedText3", BindingFlags.Static | BindingFlags.NonPublic),
                        null);
                }
            }

            if (lmeType != null && lmType != null && _languageType != null)
            {
                TryPatch(
                    lmeType,
                    "GetRawText",
                    new Type[] { lmType, _languageType },
                    typeof(ChinesePatchMod).GetMethod("Prefix_LocalizedMessageExtensions_GetRawText", BindingFlags.Static | BindingFlags.NonPublic),
                    null);
            }

            if (ltaType != null)
            {
                TryPatch(
                    ltaType,
                    "GetText",
                    Type.EmptyTypes,
                    typeof(ChinesePatchMod).GetMethod("Prefix_LocalizedTextAsset_GetText0", BindingFlags.Static | BindingFlags.NonPublic),
                    null);

                if (_languageType != null)
                {
                    TryPatch(
                        ltaType,
                        "GetText",
                        new Type[] { _languageType, typeof(string) },
                        typeof(ChinesePatchMod).GetMethod("Prefix_LocalizedTextAsset_GetText2", BindingFlags.Static | BindingFlags.NonPublic),
                        null);
                }
            }

            if (sfType != null)
            {
                TryPatch(
                    sfType,
                    "SetPreferredFallbackLanguage",
                    Type.EmptyTypes,
                    typeof(ChinesePatchMod).GetMethod("Prefix_SettingsFonts_SetPreferredFallbackLanguage", BindingFlags.Static | BindingFlags.NonPublic),
                    null);
            }

            if (mflType != null)
            {
                TryPatch(
                    mflType,
                    "Localize",
                    Type.EmptyTypes,
                    null,
                    typeof(ChinesePatchMod).GetMethod("Postfix_MaterialFromLanguage_Localize", BindingFlags.Static | BindingFlags.NonPublic));
            }
        }

        void TryPatch(Type targetType, string methodName, Type[] paramTypes, MethodInfo prefix, MethodInfo postfix)
        {
            try
            {
                MethodInfo orig = paramTypes != null
                    ? targetType.GetMethod(methodName, BindingFlags.Instance | BindingFlags.Static | BindingFlags.Public | BindingFlags.NonPublic, null, paramTypes, null)
                    : targetType.GetMethod(methodName, BindingFlags.Instance | BindingFlags.Static | BindingFlags.Public | BindingFlags.NonPublic);

                if (orig == null)
                {
                    LoggerInstance.Warning(string.Format("Hook skipped (method not found): {0}.{1}", targetType.Name, methodName));
                    return;
                }

                HarmonyInstance.Patch(
                    orig,
                    prefix != null ? new HarmonyMethod(prefix) : null,
                    postfix != null ? new HarmonyMethod(postfix) : null);

                LoggerInstance.Msg(string.Format("Hooked {0}.{1}", targetType.Name, methodName));
            }
            catch (Exception ex)
            {
                LoggerInstance.Warning(string.Format("Failed to hook {0}.{1}: {2}", targetType.Name, methodName, ex.Message));
            }
        }

        void EnsureFallbackFontInjected()
        {
            try
            {
                Type tmpSettingsType = AccessTools.TypeByName("Il2CppTMPro.TMP_Settings");
                Type tmpFontAssetType = AccessTools.TypeByName("Il2CppTMPro.TMP_FontAsset");
                Type renderModeType = AccessTools.TypeByName("UnityEngine.TextCore.LowLevel.GlyphRenderMode");
                Type popModeType = AccessTools.TypeByName("Il2CppTMPro.AtlasPopulationMode");
                if (tmpSettingsType == null || tmpFontAssetType == null || renderModeType == null || popModeType == null)
                {
                    _fallbackFontInjected = true;
                    return;
                }

                PropertyInfo instProp = tmpSettingsType.GetProperty("instance", BindingFlags.Static | BindingFlags.Public);
                object settings = instProp != null ? instProp.GetValue(null, null) : null;
                if (settings == null) return;

                PropertyInfo fbProp = tmpSettingsType.GetProperty("fallbackFontAssets", BindingFlags.Static | BindingFlags.Public);
                object fallbacksObj = fbProp != null ? fbProp.GetValue(null, null) : null;
                if (fallbacksObj == null) return;

                PropertyInfo countProp = fallbacksObj.GetType().GetProperty("Count", BindingFlags.Instance | BindingFlags.Public);
                PropertyInfo itemProp = fallbacksObj.GetType().GetProperty("Item", BindingFlags.Instance | BindingFlags.Public);
                MethodInfo addMethod = fallbacksObj.GetType().GetMethod("Add", BindingFlags.Instance | BindingFlags.Public);
                if (countProp == null || itemProp == null || addMethod == null) return;

                int count = (int)countProp.GetValue(fallbacksObj, null);
                for (int i = 0; i < count; i++)
                {
                    object f = itemProp.GetValue(fallbacksObj, new object[] { i });
                    string fname = SafeUnityName(f);
                    if (!string.IsNullOrEmpty(fname) &&
                        (fname.IndexOf("NotoSerifSC", StringComparison.OrdinalIgnoreCase) >= 0 ||
                         fname.IndexOf("SimplifiedChinese", StringComparison.OrdinalIgnoreCase) >= 0))
                    {
                        _fallbackFontInjected = true;
                        return;
                    }
                }

                string fontPath = ResolveUserDataPath(PrefFallbackFontPath.Value);
                if (!File.Exists(fontPath))
                {
                    LoggerInstance.Warning("Fallback font file not found: " + fontPath);
                    _fallbackFontInjected = true;
                    return;
                }

                if (_injectedFontAsset == null)
                {
                    MethodInfo createMethod = tmpFontAssetType.GetMethod(
                        "CreateFontAsset",
                        BindingFlags.Static | BindingFlags.Public,
                        null,
                        new Type[]
                        {
                            typeof(string), typeof(int), typeof(int), typeof(int),
                            renderModeType, typeof(int), typeof(int), popModeType, typeof(bool)
                        },
                        null);

                    if (createMethod != null)
                    {
                        object sdfaa = Enum.Parse(renderModeType, "SDFAA");
                        object dynamicMode = Enum.Parse(popModeType, "Dynamic");
                        _injectedFontAsset = createMethod.Invoke(null, new object[]
                        {
                            fontPath, 0, 48, 4, sdfaa, 1024, 1024, dynamicMode, true
                        });
                        if (_injectedFontAsset != null)
                        {
                            SafeSetUnityName(_injectedFontAsset, "NotoSerifSC-Regular-Fallback");
                            SafeDontDestroyOnLoad(_injectedFontAsset);
                        }
                    }
                }

                if (_injectedFontAsset != null)
                {
                    addMethod.Invoke(fallbacksObj, new object[] { _injectedFontAsset });
                    _fallbackFontInjected = true;
                    LoggerInstance.Msg("Injected CJK fallback TMP_FontAsset from: " + fontPath);
                }
            }
            catch (Exception ex)
            {
                LoggerInstance.Warning("EnsureFallbackFontInjected error: " + ex.Message);
                _fallbackFontInjected = true;
            }
        }

        static bool Prefix_LocalizedMessage_GetLocalizedRawText(object __instance, ref string __result)
        {
            if (Instance == null) return true;
            try
            {
                string translated;
                if (Instance.TryLookupLocalizedMessage(__instance, out translated))
                {
                    __result = translated;
                    return false;
                }
            }
            catch (Exception ex) { Instance.LogErrorOnce("GetLocalizedRawText", ex); }
            return true;
        }

        static bool Prefix_LocalizedMessage_GetLocalizedText3(object __instance, object gender, ref string __result)
        {
            if (Instance == null) return true;
            try
            {
                string translated;
                if (Instance.TryLookupLocalizedMessage(__instance, out translated))
                {
                    __result = ResolveGenderTags(translated, gender);
                    return false;
                }
            }
            catch (Exception ex) { Instance.LogErrorOnce("GetLocalizedText3", ex); }
            return true;
        }

        static bool Prefix_LocalizedMessageExtensions_GetRawText(object messageRef, ref string __result)
        {
            if (Instance == null) return true;
            try
            {
                string translated;
                if (Instance.TryLookupLocalizedMessage(messageRef, out translated))
                {
                    __result = translated;
                    return false;
                }
            }
            catch (Exception ex) { Instance.LogErrorOnce("Extensions.GetRawText", ex); }
            return true;
        }

        static bool Prefix_LocalizedTextAsset_GetText0(object __instance, ref string __result)
        {
            return TryHandleTextAsset(__instance, ref __result);
        }

        static bool Prefix_LocalizedTextAsset_GetText2(object __instance, ref string __result)
        {
            return TryHandleTextAsset(__instance, ref __result);
        }

        static bool TryHandleTextAsset(object asset, ref string result)
        {
            if (Instance == null || !Instance.PrefEnabled.Value || asset == null) return true;
            try
            {
                string key = SafeUnityName(asset);
                string text;
                if (!string.IsNullOrEmpty(key) && Instance.TextAssets.TryGetValue(key, out text) && !string.IsNullOrEmpty(text))
                {
                    result = text;
                    return false;
                }
                Instance.LogUntranslatedIfNeeded("LocalizedTextAsset", key, key, "");
            }
            catch (Exception ex) { Instance.LogErrorOnce("TryHandleTextAsset", ex); }
            return true;
        }

        static void Prefix_SettingsFonts_SetPreferredFallbackLanguage(object __instance)
        {
            if (Instance == null || !Instance.PrefForceCjkFont.Value || __instance == null) return;
            if (_sfPreferredLangProp == null || _languageType == null) return;
            try
            {
                object scVal = Enum.ToObject(_languageType, 7); // Language.SimplifiedChinese = 7
                _sfPreferredLangProp.SetValue(__instance, scVal, null);
            }
            catch (Exception ex) { Instance.LogErrorOnce("SettingsFonts", ex); }
        }

        static void Postfix_MaterialFromLanguage_Localize(object __instance)
        {
            if (Instance == null || !Instance.PrefForceCjkFont.Value || __instance == null) return;
            if (_mflSimplifiedChineseProp == null || _mflTmpTextProp == null || _tmpTextFontProp == null) return;
            try
            {
                object scFont = _mflSimplifiedChineseProp.GetValue(__instance, null);
                object tmpText = _mflTmpTextProp.GetValue(__instance, null);
                if (scFont != null && tmpText != null)
                {
                    _tmpTextFontProp.SetValue(tmpText, scFont, null);
                }
            }
            catch (Exception ex) { Instance.LogErrorOnce("MaterialFromLanguage", ex); }
        }
    }
}
