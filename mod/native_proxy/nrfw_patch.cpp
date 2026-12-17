#define WIN32_LEAN_AND_MEAN
#include <windows.h>

#include <cstdarg>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <string>
#include <vector>

#include "MinHook.h"
#include "patch_json.hpp"

namespace {

// Opaque IL2CPP handles
struct Il2CppDomain;
struct Il2CppAssembly;
struct Il2CppImage;
struct Il2CppClass;
struct Il2CppObject;
struct Il2CppString;
struct MethodInfo;
struct FieldInfo;

using FnDomainGet = Il2CppDomain* (*)();
using FnDomainGetAssemblies = const Il2CppAssembly** (*)(const Il2CppDomain*, size_t*);
using FnAssemblyGetImage = const Il2CppImage* (*)(const Il2CppAssembly*);
using FnImageGetName = const char* (*)(const Il2CppImage*);
using FnClassFromName = Il2CppClass* (*)(const Il2CppImage*, const char*, const char*);
using FnClassGetMethods = const MethodInfo* (*)(Il2CppClass*, void**);
using FnClassGetFields = FieldInfo* (*)(Il2CppClass*, void**);
using FnClassGetFieldFromName = FieldInfo* (*)(Il2CppClass*, const char*);
using FnClassIsValuetype = bool (*)(const Il2CppClass*);
using FnFieldGetName = const char* (*)(FieldInfo*);
using FnFieldGetOffset = size_t (*)(FieldInfo*);
using FnFieldStaticGetValue = void (*)(FieldInfo*, void*);
using FnMethodGetName = const char* (*)(const MethodInfo*);
using FnMethodGetFlags = uint32_t (*)(const MethodInfo*, uint32_t*);
using FnMethodGetParamCount = uint32_t (*)(const MethodInfo*);
using FnMethodGetParamName = const char* (*)(const MethodInfo*, uint32_t);
using FnStringChars = const uint16_t* (*)(Il2CppString*);
using FnStringLength = int32_t (*)(Il2CppString*);
using FnStringNewUtf16 = Il2CppString* (*)(const uint16_t*, int32_t);
using FnThreadAttach = void* (*)(Il2CppDomain*);
using FnRuntimeInvoke = Il2CppObject* (*)(const MethodInfo*, void*, void**, Il2CppObject**);
using FnObjectGetClass = Il2CppClass* (*)(Il2CppObject*);
using FnObjectUnbox = void* (*)(Il2CppObject*);

struct Il2CppApi {
    FnDomainGet domain_get = nullptr;
    FnDomainGetAssemblies domain_get_assemblies = nullptr;
    FnAssemblyGetImage assembly_get_image = nullptr;
    FnImageGetName image_get_name = nullptr;
    FnClassFromName class_from_name = nullptr;
    FnClassGetMethods class_get_methods = nullptr;
    FnClassGetFields class_get_fields = nullptr;
    FnClassGetFieldFromName class_get_field_from_name = nullptr;
    FnClassIsValuetype class_is_valuetype = nullptr;
    FnFieldGetName field_get_name = nullptr;
    FnFieldGetOffset field_get_offset = nullptr;
    FnFieldStaticGetValue field_static_get_value = nullptr;
    FnMethodGetName method_get_name = nullptr;
    FnMethodGetFlags method_get_flags = nullptr;
    FnMethodGetParamCount method_get_param_count = nullptr;
    FnMethodGetParamName method_get_param_name = nullptr;
    FnStringChars string_chars = nullptr;
    FnStringLength string_length = nullptr;
    FnStringNewUtf16 string_new_utf16 = nullptr;
    FnThreadAttach thread_attach = nullptr;
    FnRuntimeInvoke runtime_invoke = nullptr;
    FnObjectGetClass object_get_class = nullptr;
    FnObjectUnbox object_unbox = nullptr;
};

constexpr uint32_t kMethodAttrStatic = 0x0010u;

HMODULE g_selfModule = nullptr;
HANDLE g_workerThread = nullptr;
volatile LONG g_stopRequested = 0;

WCHAR g_baseDir[MAX_PATH] = {};
WCHAR g_logPath[MAX_PATH] = {};
HANDLE g_logFile = INVALID_HANDLE_VALUE;
SRWLOCK g_logLock = SRWLOCK_INIT;

SRWLOCK g_tableLock = SRWLOCK_INIT;
nrfw::PatchTables g_tables;
volatile LONG g_enabled = 1;

Il2CppApi g_il2cpp;
Il2CppDomain* g_domain = nullptr;
uintptr_t g_gaBase = 0;
uintptr_t g_gaEnd = 0;

int32_t g_zhCnLang = -1;
Il2CppClass* g_localizedMsgClass = nullptr;
bool g_msgIsValueType = false;
int32_t g_msgIdOffsetBoxed = -1;
int32_t g_msgIdOffsetUnboxed = -1;
int32_t g_msgMaxFieldOffsetBoxed = 0;

const MethodInfo* g_sysGetMethod = nullptr;
const MethodInfo* g_getActiveLanguageMethod = nullptr;
bool g_getActiveLangIsStatic = false;
const MethodInfo* g_clearCachesMethod = nullptr;
bool g_clearCachesIsStatic = false;
const MethodInfo* g_refreshBindingsMethod = nullptr;
bool g_refreshBindingsIsStatic = false;

HWND g_gameHwnd = nullptr;
WNDPROC g_origWndProc = nullptr;

volatile LONG g_hitLogCount = 0;
volatile LONG g_missLogCount = 0;

// Hook originals
using FnMsgGetRawText0 = Il2CppString* (*)(void*, const MethodInfo*);
using FnMsgGetRawText1 = Il2CppString* (*)(void*, int32_t, const MethodInfo*);
using FnMsgGetRawTextStatic1 = Il2CppString* (*)(void*, const MethodInfo*);
using FnSysGetRawForCurrStatic = Il2CppString* (*)(void*, const MethodInfo*);
using FnSysGetRawForCurrStatic2 = Il2CppString* (*)(void*, int32_t, const MethodInfo*);
using FnSysGetRawForCurrInst = Il2CppString* (*)(void*, void*, const MethodInfo*);

FnMsgGetRawText0 g_origMsgGetRawText0 = nullptr;
FnMsgGetRawText1 g_origMsgGetRawText1 = nullptr;
FnMsgGetRawTextStatic1 g_origMsgGetRawTextStatic1 = nullptr;
FnSysGetRawForCurrStatic g_origSysGetRawForCurrStatic = nullptr;
FnSysGetRawForCurrStatic2 g_origSysGetRawForCurrStatic2 = nullptr;
FnSysGetRawForCurrInst g_origSysGetRawForCurrInst = nullptr;

void InitPaths(HMODULE selfModule) {
    DWORD n = GetModuleFileNameW(selfModule, g_baseDir, MAX_PATH);
    if (n == 0 || n >= MAX_PATH) {
        GetCurrentDirectoryW(MAX_PATH, g_baseDir);
    } else {
        for (int i = static_cast<int>(n) - 1; i >= 0; --i) {
            if (g_baseDir[i] == L'\\' || g_baseDir[i] == L'/') {
                g_baseDir[i] = L'\0';
                break;
            }
        }
    }
    _snwprintf_s(g_logPath, MAX_PATH, _TRUNCATE, L"%s\\nrfw_zh_patch.log", g_baseDir);
}

void OpenLogFile() {
    AcquireSRWLockExclusive(&g_logLock);
    g_logFile = CreateFileW(
        g_logPath,
        GENERIC_WRITE,
        FILE_SHARE_READ | FILE_SHARE_WRITE,
        nullptr,
        CREATE_ALWAYS,
        FILE_ATTRIBUTE_NORMAL,
        nullptr);
    ReleaseSRWLockExclusive(&g_logLock);
}

void LogLine(const char* fmt, ...) {
    char msg[1800];
    va_list args;
    va_start(args, fmt);
    int mlen = vsnprintf(msg, sizeof(msg), fmt, args);
    va_end(args);
    if (mlen < 0) return;

    SYSTEMTIME st{};
    GetLocalTime(&st);
    char line[2048];
    int llen = snprintf(
        line,
        sizeof(line),
        "[%02u:%02u:%02u.%03u] %s\r\n",
        st.wHour,
        st.wMinute,
        st.wSecond,
        st.wMilliseconds,
        msg);
    if (llen <= 0) return;

    AcquireSRWLockExclusive(&g_logLock);
    if (g_logFile != INVALID_HANDLE_VALUE) {
        DWORD written = 0;
        WriteFile(g_logFile, line, static_cast<DWORD>(llen), &written, nullptr);
        FlushFileBuffers(g_logFile);
    }
    ReleaseSRWLockExclusive(&g_logLock);
}

bool StrIEquals(const char* a, const char* b) {
    if (!a || !b) return false;
    return _stricmp(a, b) == 0;
}

bool StrIContains(const char* haystack, const char* needle) {
    if (!haystack || !needle) return false;
    size_t hlen = strlen(haystack);
    size_t nlen = strlen(needle);
    if (nlen == 0) return true;
    if (hlen < nlen) return false;
    for (size_t i = 0; i <= hlen - nlen; ++i) {
        if (_strnicmp(haystack + i, needle, nlen) == 0) {
            return true;
        }
    }
    return false;
}

std::string Utf16ToUtf8Preview(const uint16_t* chars, int32_t len, int32_t maxChars = 48) {
    if (!chars || len <= 0) return "";
    int32_t take = len < maxChars ? len : maxChars;
    int needed = WideCharToMultiByte(CP_UTF8, 0, reinterpret_cast<const wchar_t*>(chars), take, nullptr, 0, nullptr, nullptr);
    if (needed <= 0) return "";
    std::string out(static_cast<size_t>(needed), '\0');
    WideCharToMultiByte(CP_UTF8, 0, reinterpret_cast<const wchar_t*>(chars), take, &out[0], needed, nullptr, nullptr);
    for (char& ch : out) {
        if (ch == '\r' || ch == '\n') ch = ' ';
    }
    return out;
}

bool LoadFileBytes(const WCHAR* path, std::string& outBytes) {
    HANDLE f = CreateFileW(path, GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE, nullptr, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, nullptr);
    if (f == INVALID_HANDLE_VALUE) {
        return false;
    }
    LARGE_INTEGER sz{};
    if (!GetFileSizeEx(f, &sz) || sz.QuadPart <= 0 || sz.QuadPart > 128 * 1024 * 1024) {
        CloseHandle(f);
        return false;
    }
    outBytes.resize(static_cast<size_t>(sz.QuadPart));
    DWORD totalRead = 0;
    while (totalRead < static_cast<DWORD>(sz.QuadPart)) {
        DWORD chunk = 0;
        if (!ReadFile(f, &outBytes[totalRead], static_cast<DWORD>(sz.QuadPart) - totalRead, &chunk, nullptr) || chunk == 0) {
            CloseHandle(f);
            outBytes.clear();
            return false;
        }
        totalRead += chunk;
    }
    CloseHandle(f);
    return true;
}

bool LoadPatchFromDisk() {
    WCHAR deltaPath[MAX_PATH] = {};
    WCHAR fullPath[MAX_PATH] = {};
    _snwprintf_s(deltaPath, MAX_PATH, _TRUNCATE, L"%s\\runtime_patch_delta.json", g_baseDir);
    _snwprintf_s(fullPath, MAX_PATH, _TRUNCATE, L"%s\\runtime_patch.json", g_baseDir);

    std::string jsonBytes;
    const char* usedLabel = "runtime_patch_delta.json";
    if (!LoadFileBytes(deltaPath, jsonBytes)) {
        usedLabel = "runtime_patch.json";
        if (!LoadFileBytes(fullPath, jsonBytes)) {
            LogLine("[Patch] Failed to read runtime_patch_delta.json or runtime_patch.json beside version.dll");
            return false;
        }
    }

    nrfw::PatchTables parsed;
    if (!nrfw::ParseRuntimePatchJson(jsonBytes.data(), jsonBytes.size(), parsed)) {
        LogLine("[Patch] Failed to parse JSON from %s (size=%zu)", usedLabel, jsonBytes.size());
        return false;
    }

    size_t byIdCount = parsed.byId.size();
    size_t taCount = parsed.textAssets.size();

    AcquireSRWLockExclusive(&g_tableLock);
    g_tables.byId.swap(parsed.byId);
    g_tables.textAssets.swap(parsed.textAssets);
    ReleaseSRWLockExclusive(&g_tableLock);

    LogLine("[Patch] Loaded %s: by_id=%zu, text_assets=%zu", usedLabel, byIdCount, taCount);
    return true;
}

bool ResolveIl2CppApi(HMODULE ga) {
    auto getProc = [&](auto& dst, const char* name) -> bool {
        dst = reinterpret_cast<std::remove_reference_t<decltype(dst)>>(GetProcAddress(ga, name));
        if (!dst) {
            LogLine("[IL2CPP] Missing required export: %s", name);
            return false;
        }
        return true;
    };

    bool ok = true;
    ok &= getProc(g_il2cpp.domain_get, "il2cpp_domain_get");
    ok &= getProc(g_il2cpp.domain_get_assemblies, "il2cpp_domain_get_assemblies");
    ok &= getProc(g_il2cpp.assembly_get_image, "il2cpp_assembly_get_image");
    ok &= getProc(g_il2cpp.image_get_name, "il2cpp_image_get_name");
    ok &= getProc(g_il2cpp.class_from_name, "il2cpp_class_from_name");
    ok &= getProc(g_il2cpp.class_get_methods, "il2cpp_class_get_methods");
    ok &= getProc(g_il2cpp.class_get_fields, "il2cpp_class_get_fields");
    ok &= getProc(g_il2cpp.class_get_field_from_name, "il2cpp_class_get_field_from_name");
    ok &= getProc(g_il2cpp.class_is_valuetype, "il2cpp_class_is_valuetype");
    ok &= getProc(g_il2cpp.field_get_name, "il2cpp_field_get_name");
    ok &= getProc(g_il2cpp.field_get_offset, "il2cpp_field_get_offset");
    ok &= getProc(g_il2cpp.field_static_get_value, "il2cpp_field_static_get_value");
    ok &= getProc(g_il2cpp.method_get_name, "il2cpp_method_get_name");
    ok &= getProc(g_il2cpp.method_get_flags, "il2cpp_method_get_flags");
    ok &= getProc(g_il2cpp.method_get_param_count, "il2cpp_method_get_param_count");
    ok &= getProc(g_il2cpp.method_get_param_name, "il2cpp_method_get_param_name");
    ok &= getProc(g_il2cpp.string_chars, "il2cpp_string_chars");
    ok &= getProc(g_il2cpp.string_length, "il2cpp_string_length");
    ok &= getProc(g_il2cpp.string_new_utf16, "il2cpp_string_new_utf16");
    ok &= getProc(g_il2cpp.thread_attach, "il2cpp_thread_attach");
    ok &= getProc(g_il2cpp.runtime_invoke, "il2cpp_runtime_invoke");
    ok &= getProc(g_il2cpp.object_get_class, "il2cpp_object_get_class");
    g_il2cpp.object_unbox = reinterpret_cast<FnObjectUnbox>(GetProcAddress(ga, "il2cpp_object_unbox"));

    auto* dos = reinterpret_cast<const IMAGE_DOS_HEADER*>(ga);
    auto* nt = reinterpret_cast<const IMAGE_NT_HEADERS64*>(reinterpret_cast<const uint8_t*>(ga) + dos->e_lfanew);
    g_gaBase = reinterpret_cast<uintptr_t>(ga);
    g_gaEnd = g_gaBase + nt->OptionalHeader.SizeOfImage;
    LogLine("[IL2CPP] GameAssembly.dll range: 0x%llX .. 0x%llX",
            static_cast<unsigned long long>(g_gaBase),
            static_cast<unsigned long long>(g_gaEnd));
    return ok;
}

void* GetMethodPointerChecked(const MethodInfo* m) {
    if (!m) return nullptr;
    void* ptr = *reinterpret_cast<void* const*>(m);
    uintptr_t addr = reinterpret_cast<uintptr_t>(ptr);
    if (addr >= g_gaBase && addr < g_gaEnd) {
        return ptr;
    }
    return nullptr;
}

Il2CppObject* GetLocalizationSystemInstance() {
    if (!g_sysGetMethod) return nullptr;
    Il2CppObject* exc = nullptr;
    Il2CppObject* inst = g_il2cpp.runtime_invoke(g_sysGetMethod, nullptr, nullptr, &exc);
    if (exc) {
        LogLine("[IL2CPP] LocalizationSystem::Get() threw exc=%p", exc);
        return nullptr;
    }
    return inst;
}

bool IsCurrentLanguageZhCn() {
    if (g_zhCnLang < 0 || !g_getActiveLanguageMethod) {
        return true;
    }
    void* thisObj = nullptr;
    if (!g_getActiveLangIsStatic) {
        thisObj = GetLocalizationSystemInstance();
        if (!thisObj) return true;
    }
    Il2CppObject* exc = nullptr;
    Il2CppObject* res = g_il2cpp.runtime_invoke(g_getActiveLanguageMethod, thisObj, nullptr, &exc);
    if (exc || !res) {
        return true;
    }
    int32_t langVal = -1;
    if (g_il2cpp.object_unbox) {
        langVal = *reinterpret_cast<int32_t*>(g_il2cpp.object_unbox(res));
    } else {
        langVal = *reinterpret_cast<int32_t*>(reinterpret_cast<uint8_t*>(res) + sizeof(void*) * 2);
    }
    return langVal == g_zhCnLang;
}

Il2CppString* TryTranslateById(Il2CppString* idStr, const char* sourceTag) {
    if (!idStr || InterlockedCompareExchange(&g_enabled, 0, 0) == 0) {
        return nullptr;
    }
    const uint16_t* chars = g_il2cpp.string_chars(idStr);
    int32_t len = g_il2cpp.string_length(idStr);
    if (!chars || len <= 0) {
        return nullptr;
    }

    std::u16string key(reinterpret_cast<const char16_t*>(chars), static_cast<size_t>(len));
    std::u16string val;
    bool found = false;

    AcquireSRWLockShared(&g_tableLock);
    auto it = g_tables.byId.find(key);
    if (it != g_tables.byId.end()) {
        val = it->second;
        found = true;
    }
    ReleaseSRWLockShared(&g_tableLock);

    if (found && !val.empty()) {
        LONG hits = InterlockedIncrement(&g_hitLogCount);
        if (hits <= 10) {
            std::string keyUtf8 = Utf16ToUtf8Preview(chars, len, 64);
            std::string valUtf8 = Utf16ToUtf8Preview(reinterpret_cast<const uint16_t*>(val.data()), static_cast<int32_t>(val.size()), 48);
            LogLine("[Hook %s] HIT #%ld id=\"%s\" -> \"%s\"", sourceTag, hits, keyUtf8.c_str(), valUtf8.c_str());
        }
        return g_il2cpp.string_new_utf16(reinterpret_cast<const uint16_t*>(val.data()), static_cast<int32_t>(val.size()));
    }

    LONG misses = InterlockedIncrement(&g_missLogCount);
    if (misses <= 5) {
        std::string keyUtf8 = Utf16ToUtf8Preview(chars, len, 64);
        LogLine("[Hook %s] MISS #%ld id=\"%s\"", sourceTag, misses, keyUtf8.c_str());
    }
    return nullptr;
}

Il2CppString* ReadLocalizedMessageId(void* objOrStruct, bool fromInstanceMethod) {
    if (!objOrStruct) return nullptr;
    int32_t offset = -1;
    if (fromInstanceMethod) {
        offset = g_msgIsValueType ? g_msgIdOffsetUnboxed : g_msgIdOffsetBoxed;
    } else {
        if (!g_msgIsValueType) {
            offset = g_msgIdOffsetBoxed;
        } else if (g_msgMaxFieldOffsetBoxed >= 24) {
            // Struct > 8 bytes is passed by pointer to unboxed copy in Win64 ABI
            offset = g_msgIdOffsetUnboxed;
        } else {
            // Single 8-byte pointer field struct passed directly in RCX
            return reinterpret_cast<Il2CppString*>(objOrStruct);
        }
    }
    if (offset < 0) return nullptr;
    return *reinterpret_cast<Il2CppString* const*>(reinterpret_cast<const uint8_t*>(objOrStruct) + offset);
}

Il2CppString* Hook_MsgGetRawText0(void* self, const MethodInfo* method) {
    if (InterlockedCompareExchange(&g_enabled, 0, 0) != 0 && IsCurrentLanguageZhCn()) {
        Il2CppString* patched = TryTranslateById(ReadLocalizedMessageId(self, true), "LocalizedMessage::GetRawText()");
        if (patched) return patched;
    }
    return g_origMsgGetRawText0(self, method);
}

Il2CppString* Hook_MsgGetRawText1(void* self, int32_t lang, const MethodInfo* method) {
    if (InterlockedCompareExchange(&g_enabled, 0, 0) != 0 && (g_zhCnLang < 0 || lang == g_zhCnLang)) {
        Il2CppString* patched = TryTranslateById(ReadLocalizedMessageId(self, true), "LocalizedMessage::GetRawText(lang)");
        if (patched) return patched;
    }
    return g_origMsgGetRawText1(self, lang, method);
}

Il2CppString* Hook_MsgGetRawTextStatic1(void* msg, const MethodInfo* method) {
    if (InterlockedCompareExchange(&g_enabled, 0, 0) != 0 && IsCurrentLanguageZhCn()) {
        Il2CppString* patched = TryTranslateById(ReadLocalizedMessageId(msg, false), "LocalizedMessage::GetRawText(msg)");
        if (patched) return patched;
    }
    return g_origMsgGetRawTextStatic1(msg, method);
}

Il2CppString* Hook_SysGetRawForCurrStatic(void* msg, const MethodInfo* method) {
    if (InterlockedCompareExchange(&g_enabled, 0, 0) != 0 && IsCurrentLanguageZhCn()) {
        Il2CppString* patched = TryTranslateById(ReadLocalizedMessageId(msg, false), "LocalizationSystem::GetRawTextForCurrentLanguage(1)");
        if (patched) return patched;
    }
    return g_origSysGetRawForCurrStatic(msg, method);
}

Il2CppString* Hook_SysGetRawForCurrStatic2(void* msg, int32_t lang, const MethodInfo* method) {
    if (InterlockedCompareExchange(&g_enabled, 0, 0) != 0 && (g_zhCnLang < 0 || lang == g_zhCnLang)) {
        Il2CppString* patched = TryTranslateById(ReadLocalizedMessageId(msg, false), "LocalizationSystem::GetRawTextForCurrentLanguage(msg,lang)");
        if (patched) return patched;
    }
    return g_origSysGetRawForCurrStatic2(msg, lang, method);
}

Il2CppString* Hook_SysGetRawForCurrInst(void* self, void* msg, const MethodInfo* method) {
    if (InterlockedCompareExchange(&g_enabled, 0, 0) != 0 && IsCurrentLanguageZhCn()) {
        Il2CppString* patched = TryTranslateById(ReadLocalizedMessageId(msg, false), "LocalizationSystem::GetRawTextForCurrentLanguage(inst)");
        if (patched) return patched;
    }
    return g_origSysGetRawForCurrInst(self, msg, method);
}

void InspectAndLogClassMethods(Il2CppClass* cls, const char* clsLabel) {
    if (!cls) {
        LogLine("[Inspect] %s NOT FOUND", clsLabel);
        return;
    }
    void* iter = nullptr;
    while (const MethodInfo* m = g_il2cpp.class_get_methods(cls, &iter)) {
        const char* mname = g_il2cpp.method_get_name(m);
        uint32_t iflags = 0;
        uint32_t flags = g_il2cpp.method_get_flags(m, &iflags);
        bool isStatic = (flags & kMethodAttrStatic) != 0;
        uint32_t pcount = g_il2cpp.method_get_param_count(m);
        void* rawPtr = *reinterpret_cast<void* const*>(m);
        void* gaPtr = GetMethodPointerChecked(m);

        std::string params;
        for (uint32_t i = 0; i < pcount; ++i) {
            const char* pname = g_il2cpp.method_get_param_name(m, i);
            if (i > 0) params += ", ";
            params += (pname ? pname : "?");
        }
        LogLine("[Method] %s::%s(%s) static=%d pcount=%u raw=%p inGA=%d",
                clsLabel,
                mname ? mname : "?",
                params.c_str(),
                isStatic ? 1 : 0,
                pcount,
                rawPtr,
                gaPtr ? 1 : 0);
    }
}

void InspectLocalizedMessageFields(Il2CppClass* cls) {
    g_msgIsValueType = g_il2cpp.class_is_valuetype(cls);
    LogLine("[Inspect] LocalizedMessage is_valuetype=%d", g_msgIsValueType ? 1 : 0);

    int32_t fallbackFirstStringOrField = -1;
    void* iter = nullptr;
    while (FieldInfo* f = g_il2cpp.class_get_fields(cls, &iter)) {
        const char* fname = g_il2cpp.field_get_name(f);
        size_t off = g_il2cpp.field_get_offset(f);
        LogLine("[Field] LocalizedMessage::%s offset=%zu (0x%zX)", fname ? fname : "?", off, off);
        if (off >= 16 && static_cast<int32_t>(off) > g_msgMaxFieldOffsetBoxed) {
            g_msgMaxFieldOffsetBoxed = static_cast<int32_t>(off);
        }
        if (fname && (StrIEquals(fname, "Id") || StrIEquals(fname, "_id") || StrIEquals(fname, "m_id") || StrIEquals(fname, "id"))) {
            g_msgIdOffsetBoxed = static_cast<int32_t>(off);
        }
        if (fallbackFirstStringOrField < 0 && off >= 16) {
            fallbackFirstStringOrField = static_cast<int32_t>(off);
        }
    }
    if (g_msgIdOffsetBoxed < 0) {
        g_msgIdOffsetBoxed = fallbackFirstStringOrField;
    }
    if (g_msgIdOffsetBoxed >= 16) {
        g_msgIdOffsetUnboxed = g_msgIdOffsetBoxed - 16;
    }
    LogLine("[Inspect] Selected Id offsets: boxed=%d unboxed=%d maxBoxed=%d",
            g_msgIdOffsetBoxed, g_msgIdOffsetUnboxed, g_msgMaxFieldOffsetBoxed);
}

void ResolveLanguageEnum(Il2CppClass* langCls) {
    if (!langCls) {
        LogLine("[Inspect] Moon.Forsaken.Language NOT FOUND");
        return;
    }
    void* iter = nullptr;
    while (FieldInfo* f = g_il2cpp.class_get_fields(langCls, &iter)) {
        const char* fname = g_il2cpp.field_get_name(f);
        if (!fname || StrIEquals(fname, "value__")) continue;
        int32_t val = -1;
        g_il2cpp.field_static_get_value(f, &val);
        LogLine("[Enum] Language::%s = %d", fname, val);
        if (StrIEquals(fname, "SimplifiedChinese")) {
            g_zhCnLang = val;
        }
    }
    LogLine("[Inspect] Resolved SimplifiedChinese = %d", g_zhCnLang);
}

void InvokeRefreshBindings() {
    if (!g_domain) return;
    g_il2cpp.thread_attach(g_domain);
    const MethodInfo* target = g_clearCachesMethod ? g_clearCachesMethod : g_refreshBindingsMethod;
    bool isStatic = g_clearCachesMethod ? g_clearCachesIsStatic : g_refreshBindingsIsStatic;
    if (!target) {
        LogLine("[Refresh] No ClearCachesAndRefreshAllBindings / RefreshAllBindings method found");
        return;
    }
    Il2CppObject* sys = nullptr;
    if (!isStatic) {
        sys = GetLocalizationSystemInstance();
        if (!sys) {
            LogLine("[Refresh] LocalizationSystem::Get() returned null");
            return;
        }
    }
    Il2CppObject* exc = nullptr;
    g_il2cpp.runtime_invoke(target, isStatic ? nullptr : sys, nullptr, &exc);
    LogLine("[Refresh] Invoked %s (static=%d, inst=%p), exc=%p",
            g_il2cpp.method_get_name(target), isStatic ? 1 : 0, sys, exc);
}

LRESULT CALLBACK HookedWndProc(HWND hwnd, UINT msg, WPARAM wParam, LPARAM lParam) {
    if (msg == WM_KEYDOWN && (lParam & (1LL << 30)) == 0) {
        if (wParam == VK_F8) {
            LONG next = InterlockedXor(&g_enabled, 1) ^ 1;
            LogLine("[Hotkey F8] Patch enabled = %ld", next);
            InvokeRefreshBindings();
        } else if (wParam == VK_F9) {
            LogLine("[Hotkey F9] Reloading patch JSON...");
            LoadPatchFromDisk();
            InvokeRefreshBindings();
        }
    }
    return CallWindowProcW(g_origWndProc, hwnd, msg, wParam, lParam);
}

struct EnumWinCtx {
    DWORD pid;
    HWND unityWnd;
    HWND fallbackWnd;
};

BOOL CALLBACK EnumWindowsProc(HWND hwnd, LPARAM lParam) {
    auto* ctx = reinterpret_cast<EnumWinCtx*>(lParam);
    DWORD winPid = 0;
    GetWindowThreadProcessId(hwnd, &winPid);
    if (winPid != ctx->pid) return TRUE;

    WCHAR clsName[128] = {};
    GetClassNameW(hwnd, clsName, 128);
    if (wcscmp(clsName, L"UnityWndClass") == 0) {
        ctx->unityWnd = hwnd;
        return FALSE;
    }
    if (!ctx->fallbackWnd && IsWindowVisible(hwnd) && GetWindowTextLengthW(hwnd) > 0) {
        ctx->fallbackWnd = hwnd;
    }
    return TRUE;
}

void AttachWindowHotkeyHook() {
    DWORD pid = GetCurrentProcessId();
    for (int attempt = 0; attempt < 60 && InterlockedCompareExchange(&g_stopRequested, 0, 0) == 0; ++attempt) {
        EnumWinCtx ctx{pid, nullptr, nullptr};
        EnumWindows(EnumWindowsProc, reinterpret_cast<LPARAM>(&ctx));
        HWND hwnd = ctx.unityWnd ? ctx.unityWnd : ctx.fallbackWnd;
        if (hwnd) {
            SetLastError(0);
            LONG_PTR prev = SetWindowLongPtrW(hwnd, GWLP_WNDPROC, reinterpret_cast<LONG_PTR>(HookedWndProc));
            if (prev != 0 || GetLastError() == 0) {
                g_gameHwnd = hwnd;
                g_origWndProc = reinterpret_cast<WNDPROC>(prev);
                LogLine("[Window] Subclassed HWND=%p for F8/F9 hotkeys", hwnd);
                return;
            }
        }
        Sleep(500);
    }
    LogLine("[Window] Warning: Unity game window not found within timeout; hotkeys unavailable");
}

bool CreateAndLogHook(void* target, void* detour, void** orig, const char* label) {
    if (!target) return false;
    MH_STATUS st = MH_CreateHook(target, detour, orig);
    LogLine("[MinHook] MH_CreateHook(%s @ %p) -> %d", label, target, static_cast<int>(st));
    return st == MH_OK;
}

DWORD WINAPI InitWorkerThread(LPVOID) {
    InitPaths(g_selfModule);
    OpenLogFile();
    LogLine("=== NRFW Open Beta Standalone ZH Proxy Starting ===");
    LoadPatchFromDisk();

    HMODULE ga = nullptr;
    for (int i = 0; i < 120 && InterlockedCompareExchange(&g_stopRequested, 0, 0) == 0; ++i) {
        ga = GetModuleHandleW(L"GameAssembly.dll");
        if (ga) break;
        Sleep(500);
    }
    if (!ga) {
        LogLine("[Init] Timeout waiting for GameAssembly.dll");
        return 0;
    }
    LogLine("[Init] Found GameAssembly.dll at %p", ga);

    if (!ResolveIl2CppApi(ga)) {
        return 0;
    }

    const Il2CppImage* forsakenImg = nullptr;
    for (int i = 0; i < 120 && InterlockedCompareExchange(&g_stopRequested, 0, 0) == 0; ++i) {
        g_domain = g_il2cpp.domain_get();
        if (g_domain) {
            size_t asmCount = 0;
            const Il2CppAssembly** asms = g_il2cpp.domain_get_assemblies(g_domain, &asmCount);
            if (asms && asmCount > 0) {
                for (size_t a = 0; a < asmCount; ++a) {
                    const Il2CppImage* img = g_il2cpp.assembly_get_image(asms[a]);
                    const char* iname = img ? g_il2cpp.image_get_name(img) : nullptr;
                    if (iname && StrIContains(iname, "__forsaken")) {
                        forsakenImg = img;
                        break;
                    }
                }
            }
        }
        if (forsakenImg) break;
        Sleep(500);
    }
    if (!forsakenImg || !g_domain) {
        LogLine("[Init] Timeout waiting for IL2CPP domain or __forsaken assembly");
        return 0;
    }

    g_il2cpp.thread_attach(g_domain);
    LogLine("[Init] Attached IL2CPP domain=%p image=%s", g_domain, g_il2cpp.image_get_name(forsakenImg));

    Il2CppClass* langCls = g_il2cpp.class_from_name(forsakenImg, "Moon.Forsaken", "Language");
    Il2CppClass* msgCls = g_il2cpp.class_from_name(forsakenImg, "Moon.Forsaken", "LocalizedMessage");
    Il2CppClass* sysCls = g_il2cpp.class_from_name(forsakenImg, "Moon.Forsaken", "LocalizationSystem");
    Il2CppClass* assetCls = g_il2cpp.class_from_name(forsakenImg, "Moon.Forsaken", "LocalizedTextAsset");

    ResolveLanguageEnum(langCls);
    if (msgCls) {
        g_localizedMsgClass = msgCls;
        InspectLocalizedMessageFields(msgCls);
    }
    InspectAndLogClassMethods(msgCls, "LocalizedMessage");
    InspectAndLogClassMethods(sysCls, "LocalizationSystem");
    InspectAndLogClassMethods(assetCls, "LocalizedTextAsset");

    MH_STATUS mhInit = MH_Initialize();
    LogLine("[MinHook] MH_Initialize() -> %d", static_cast<int>(mhInit));
    if (mhInit != MH_OK && mhInit != MH_ERROR_ALREADY_INITIALIZED) {
        return 0;
    }

    int hooksCreated = 0;

    if (msgCls && g_msgIdOffsetBoxed >= 0) {
        void* iter = nullptr;
        while (const MethodInfo* m = g_il2cpp.class_get_methods(msgCls, &iter)) {
            const char* mname = g_il2cpp.method_get_name(m);
            if (!mname || !StrIEquals(mname, "GetRawText")) continue;
            uint32_t iflags = 0;
            bool isStatic = (g_il2cpp.method_get_flags(m, &iflags) & kMethodAttrStatic) != 0;
            uint32_t pcount = g_il2cpp.method_get_param_count(m);
            void* target = GetMethodPointerChecked(m);
            if (!target) continue;

            if (!isStatic && pcount == 0 && !g_origMsgGetRawText0) {
                if (CreateAndLogHook(target, reinterpret_cast<void*>(Hook_MsgGetRawText0), reinterpret_cast<void**>(&g_origMsgGetRawText0), "LocalizedMessage::GetRawText()")) {
                    ++hooksCreated;
                }
            } else if (!isStatic && pcount == 1 && !g_origMsgGetRawText1) {
                if (CreateAndLogHook(target, reinterpret_cast<void*>(Hook_MsgGetRawText1), reinterpret_cast<void**>(&g_origMsgGetRawText1), "LocalizedMessage::GetRawText(lang)")) {
                    ++hooksCreated;
                }
            } else if (isStatic && pcount == 1 && !g_origMsgGetRawTextStatic1) {
                if (CreateAndLogHook(target, reinterpret_cast<void*>(Hook_MsgGetRawTextStatic1), reinterpret_cast<void**>(&g_origMsgGetRawTextStatic1), "LocalizedMessage::GetRawText(msg)")) {
                    ++hooksCreated;
                }
            }
        }
    }

    if (sysCls) {
        void* iter = nullptr;
        while (const MethodInfo* m = g_il2cpp.class_get_methods(sysCls, &iter)) {
            const char* mname = g_il2cpp.method_get_name(m);
            if (!mname) continue;
            uint32_t iflags = 0;
            bool isStatic = (g_il2cpp.method_get_flags(m, &iflags) & kMethodAttrStatic) != 0;
            uint32_t pcount = g_il2cpp.method_get_param_count(m);

            if (isStatic && pcount == 0 && StrIEquals(mname, "Get")) {
                g_sysGetMethod = m;
            } else if (pcount == 0 && StrIEquals(mname, "get_ActiveLanguage")) {
                g_getActiveLanguageMethod = m;
                g_getActiveLangIsStatic = isStatic;
            } else if (pcount == 0 && StrIEquals(mname, "ClearCachesAndRefreshAllBindings")) {
                g_clearCachesMethod = m;
                g_clearCachesIsStatic = isStatic;
            } else if (pcount == 0 && StrIEquals(mname, "RefreshAllBindings")) {
                g_refreshBindingsMethod = m;
                g_refreshBindingsIsStatic = isStatic;
            } else if (StrIEquals(mname, "GetRawTextForCurrentLanguage") && g_msgIdOffsetBoxed >= 0) {
                void* target = GetMethodPointerChecked(m);
                if (!target) continue;
                if (isStatic && pcount == 2 && !g_origSysGetRawForCurrStatic2) {
                    if (CreateAndLogHook(target, reinterpret_cast<void*>(Hook_SysGetRawForCurrStatic2), reinterpret_cast<void**>(&g_origSysGetRawForCurrStatic2), "LocalizationSystem::GetRawTextForCurrentLanguage(msg,lang)")) {
                        ++hooksCreated;
                    }
                } else if (isStatic && pcount == 1 && !g_origSysGetRawForCurrStatic) {
                    if (CreateAndLogHook(target, reinterpret_cast<void*>(Hook_SysGetRawForCurrStatic), reinterpret_cast<void**>(&g_origSysGetRawForCurrStatic), "LocalizationSystem::GetRawTextForCurrentLanguage(1)")) {
                        ++hooksCreated;
                    }
                } else if (!isStatic && pcount == 1 && !g_origSysGetRawForCurrInst) {
                    if (CreateAndLogHook(target, reinterpret_cast<void*>(Hook_SysGetRawForCurrInst), reinterpret_cast<void**>(&g_origSysGetRawForCurrInst), "LocalizationSystem::GetRawTextForCurrentLanguage(inst)")) {
                        ++hooksCreated;
                    }
                }
            }
        }
    }

    if (hooksCreated > 0) {
        MH_STATUS en = MH_EnableHook(MH_ALL_HOOKS);
        LogLine("[MinHook] MH_EnableHook(MH_ALL_HOOKS) -> %d (hooks=%d)", static_cast<int>(en), hooksCreated);
    } else {
        LogLine("[MinHook] WARNING: 0 hooks created!");
    }

    AttachWindowHotkeyHook();
    LogLine("[Init] Ready. Press F8 to toggle vanilla/patched CN, F9 to hot-reload JSON.");
    return 0;
}

}  // namespace

extern "C" void NrfwPatchStart(HMODULE selfModule) {
    g_selfModule = selfModule;
    g_workerThread = CreateThread(nullptr, 0, InitWorkerThread, nullptr, 0, nullptr);
}

extern "C" void NrfwPatchStop(void) {
    InterlockedExchange(&g_stopRequested, 1);
    if (g_gameHwnd && g_origWndProc) {
        SetWindowLongPtrW(g_gameHwnd, GWLP_WNDPROC, reinterpret_cast<LONG_PTR>(g_origWndProc));
        g_origWndProc = nullptr;
        g_gameHwnd = nullptr;
    }
    MH_DisableHook(MH_ALL_HOOKS);
    MH_Uninitialize();
    if (g_workerThread) {
        WaitForSingleObject(g_workerThread, 1500);
        CloseHandle(g_workerThread);
        g_workerThread = nullptr;
    }
    AcquireSRWLockExclusive(&g_logLock);
    if (g_logFile != INVALID_HANDLE_VALUE) {
        CloseHandle(g_logFile);
        g_logFile = INVALID_HANDLE_VALUE;
    }
    ReleaseSRWLockExclusive(&g_logLock);
}
