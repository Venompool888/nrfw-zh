#define WIN32_LEAN_AND_MEAN
#include <windows.h>

#include <cstdarg>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <new>
#include <string>
#include <string_view>
#include <unordered_map>
#include <unordered_set>
#include <utility>
#include <vector>

#include "MinHook.h"
#include "patch_json.hpp"

namespace {

constexpr const char* kProxyVersion = "v0.3.4-standalone";

constexpr uint32_t kMethodAttrStatic = 0x0010u;
constexpr uint32_t kFieldAttrStatic = 0x0010u;
constexpr uint32_t kFieldAttrLiteral = 0x0040u;
constexpr int kIl2CppTypeVoid = 0x01;
constexpr int kIl2CppTypeBoolean = 0x02;
constexpr int kIl2CppTypeString = 0x0E;

#ifndef LOAD_LIBRARY_SEARCH_SYSTEM32
#define LOAD_LIBRARY_SEARCH_SYSTEM32 0x00000800
#endif

// Opaque IL2CPP handles
struct Il2CppDomain;
struct Il2CppAssembly;
struct Il2CppImage;
struct Il2CppClass;
struct Il2CppObject;
struct Il2CppString;
struct Il2CppType;
struct Il2CppThread;
struct MethodInfo;
struct FieldInfo;

using FnDomainGet = Il2CppDomain* (*)();
using FnDomainGetAssemblies = const Il2CppAssembly** (*)(const Il2CppDomain*, size_t*);
using FnAssemblyGetImage = const Il2CppImage* (*)(const Il2CppAssembly*);
using FnImageGetName = const char* (*)(const Il2CppImage*);
using FnThreadCurrent = Il2CppThread* (*)();
using FnClassFromName = Il2CppClass* (*)(const Il2CppImage*, const char*, const char*);
using FnClassFromType = Il2CppClass* (*)(const Il2CppType*);
using FnClassGetParent = Il2CppClass* (*)(Il2CppClass*);
using FnClassGetMethods = const MethodInfo* (*)(Il2CppClass*, void**);
using FnClassGetFields = FieldInfo* (*)(Il2CppClass*, void**);
using FnClassGetFieldFromName = FieldInfo* (*)(Il2CppClass*, const char*);
using FnClassIsValuetype = bool (*)(const Il2CppClass*);
using FnClassValueSize = int32_t (*)(Il2CppClass*, uint32_t*);
using FnFieldGetName = const char* (*)(FieldInfo*);
using FnFieldGetOffset = size_t (*)(FieldInfo*);
using FnFieldGetFlags = int32_t (*)(FieldInfo*);
using FnFieldGetType = const Il2CppType* (*)(FieldInfo*);
using FnFieldStaticGetValue = void (*)(FieldInfo*, void*);
using FnTypeGetType = int (*)(const Il2CppType*);
using FnMethodGetName = const char* (*)(const MethodInfo*);
using FnMethodGetFlags = uint32_t (*)(const MethodInfo*, uint32_t*);
using FnMethodGetParamCount = uint32_t (*)(const MethodInfo*);
using FnMethodGetParam = const Il2CppType* (*)(const MethodInfo*, uint32_t);
using FnMethodGetParamName = const char* (*)(const MethodInfo*, uint32_t);
using FnMethodGetReturnType = const Il2CppType* (*)(const MethodInfo*);
using FnStringChars = const uint16_t* (*)(Il2CppString*);
using FnStringLength = int32_t (*)(Il2CppString*);
using FnStringNewUtf16 = Il2CppString* (*)(const uint16_t*, int32_t);
using FnRuntimeInvoke = Il2CppObject* (*)(const MethodInfo*, void*, void**, Il2CppObject**);
using FnObjectGetClass = Il2CppClass* (*)(Il2CppObject*);
using FnObjectUnbox = void* (*)(Il2CppObject*);
using FnGcIsIncremental = bool (*)();
using FnGcHandleNew = uintptr_t (*)(Il2CppObject*, bool);
using FnGcHandleNewWeakref = uintptr_t (*)(Il2CppObject*, bool);
using FnGcHandleGetTarget = Il2CppObject* (*)(uintptr_t);
using FnGcHandleFree = void (*)(uintptr_t);

struct Il2CppApi {
    FnDomainGet domain_get = nullptr;
    FnDomainGetAssemblies domain_get_assemblies = nullptr;
    FnAssemblyGetImage assembly_get_image = nullptr;
    FnImageGetName image_get_name = nullptr;
    FnClassFromName class_from_name = nullptr;
    FnClassFromType class_from_type = nullptr;
    FnClassGetParent class_get_parent = nullptr;
    FnClassGetMethods class_get_methods = nullptr;
    FnClassGetFields class_get_fields = nullptr;
    FnClassGetFieldFromName class_get_field_from_name = nullptr;
    FnClassIsValuetype class_is_valuetype = nullptr;
    FnClassValueSize class_value_size = nullptr;
    FnFieldGetName field_get_name = nullptr;
    FnFieldGetOffset field_get_offset = nullptr;
    FnFieldGetFlags field_get_flags = nullptr;
    FnFieldGetType field_get_type = nullptr;
    FnFieldStaticGetValue field_static_get_value = nullptr;
    FnTypeGetType type_get_type = nullptr;
    FnMethodGetName method_get_name = nullptr;
    FnMethodGetFlags method_get_flags = nullptr;
    FnMethodGetParamCount method_get_param_count = nullptr;
    FnMethodGetParam method_get_param = nullptr;
    FnMethodGetParamName method_get_param_name = nullptr;
    FnMethodGetReturnType method_get_return_type = nullptr;
    FnStringChars string_chars = nullptr;
    FnStringLength string_length = nullptr;
    FnStringNewUtf16 string_new_utf16 = nullptr;
    FnRuntimeInvoke runtime_invoke = nullptr;
    FnObjectGetClass object_get_class = nullptr;
    FnObjectUnbox object_unbox = nullptr;
    FnGcIsIncremental gc_is_incremental = nullptr;
    FnGcHandleNew gchandle_new = nullptr;
    FnGcHandleNewWeakref gchandle_new_weakref = nullptr;
    FnGcHandleGetTarget gchandle_get_target = nullptr;
    FnGcHandleFree gchandle_free = nullptr;
};

using FnEnumThreadWindows = BOOL(WINAPI*)(DWORD, WNDENUMPROC, LPARAM);
using FnGetClassNameW = int(WINAPI*)(HWND, LPWSTR, int);
using FnGetWindowThreadProcessId = DWORD(WINAPI*)(HWND, LPDWORD);
using FnGetWindowLongPtrW = LONG_PTR(WINAPI*)(HWND, int);
using FnSetWindowLongPtrW = LONG_PTR(WINAPI*)(HWND, int, LONG_PTR);
using FnCallWindowProcW = LRESULT(WINAPI*)(WNDPROC, HWND, UINT, WPARAM, LPARAM);
using FnDefWindowProcW = LRESULT(WINAPI*)(HWND, UINT, WPARAM, LPARAM);

struct User32Api {
    FnEnumThreadWindows enum_thread_windows = nullptr;
    FnGetClassNameW get_class_name_w = nullptr;
    FnGetWindowThreadProcessId get_window_thread_process_id = nullptr;
    FnGetWindowLongPtrW get_window_long_ptr_w = nullptr;
    FnSetWindowLongPtrW set_window_long_ptr_w = nullptr;
    FnCallWindowProcW call_window_proc_w = nullptr;
    FnDefWindowProcW def_window_proc_w = nullptr;
};

struct FlatSlot {
    uint64_t hash = 0;  // 0 = empty; real hashes always |= 1
    uint32_t keyOff = 0;
    uint32_t keyLen = 0;
    uint32_t valOff = 0;
    uint32_t valLen = 0;
    Il2CppString* volatile cached = nullptr;
};

struct FlatU16Table {
    std::vector<char16_t> arena;
    std::vector<FlatSlot> slots;
    uint32_t mask = 0;
    size_t count = 0;

    static inline uint64_t HashU16(const char16_t* data, size_t len) noexcept {
        uint64_t h = 14695981039346656037ULL;
        for (size_t i = 0; i < len; ++i) {
            h ^= static_cast<uint64_t>(data[i]);
            h *= 1099511628211ULL;
        }
        h ^= h >> 33;
        return h | 1ULL;
    }

    bool Empty() const noexcept {
        return count == 0 || slots.empty();
    }

    std::u16string_view ValView(const FlatSlot& s) const noexcept {
        if (s.valLen == 0) {
            return std::u16string_view();
        }
        return std::u16string_view(arena.data() + s.valOff, s.valLen);
    }

    FlatSlot* Find(const char16_t* key, size_t len) noexcept {
        if (count == 0 || slots.empty() || !key || len == 0) {
            return nullptr;
        }
        uint64_t h = HashU16(key, len);
        uint32_t idx = static_cast<uint32_t>(h) & mask;
        for (;;) {
            FlatSlot& s = slots[idx];
            if (s.hash == 0) {
                return nullptr;
            }
            if (s.hash == h && s.keyLen == len &&
                memcmp(arena.data() + s.keyOff, key, len * sizeof(char16_t)) == 0) {
                return &s;
            }
            idx = (idx + 1u) & mask;
        }
    }

    const FlatSlot* Find(const char16_t* key, size_t len) const noexcept {
        return const_cast<FlatU16Table*>(this)->Find(key, len);
    }

    bool Contains(const char16_t* key, size_t len) const noexcept {
        return Find(key, len) != nullptr;
    }

    void BuildFromMap(const nrfw::U16Map& src) {
        arena.clear();
        slots.clear();
        mask = 0;
        count = 0;
        if (src.empty()) {
            return;
        }
        size_t totalChars = 0;
        size_t validCount = 0;
        for (const auto& kv : src) {
            if (!kv.first.empty() && !kv.second.empty()) {
                totalChars += kv.first.size() + kv.second.size();
                ++validCount;
            }
        }
        if (validCount == 0) {
            return;
        }
        size_t cap = 16;
        while (cap < validCount * 2) {
            cap <<= 1;
        }
        arena.reserve(totalChars);
        slots.assign(cap, FlatSlot{});
        mask = static_cast<uint32_t>(cap - 1);
        count = validCount;

        for (const auto& kv : src) {
            if (kv.first.empty() || kv.second.empty()) {
                continue;
            }
            uint32_t kOff = static_cast<uint32_t>(arena.size());
            uint32_t kLen = static_cast<uint32_t>(kv.first.size());
            arena.insert(arena.end(), kv.first.begin(), kv.first.end());
            uint32_t vOff = static_cast<uint32_t>(arena.size());
            uint32_t vLen = static_cast<uint32_t>(kv.second.size());
            arena.insert(arena.end(), kv.second.begin(), kv.second.end());

            uint64_t h = HashU16(kv.first.data(), kLen);
            uint32_t idx = static_cast<uint32_t>(h) & mask;
            while (slots[idx].hash != 0) {
                idx = (idx + 1u) & mask;
            }
            slots[idx] = FlatSlot{h, kOff, kLen, vOff, vLen, nullptr};
        }
    }

    void BuildSuffixSetFromNamedMaps(const nrfw::U16Map* const* maps, size_t numMaps) {
        arena.clear();
        slots.clear();
        mask = 0;
        count = 0;
        size_t totalReserve = 0;
        for (size_t i = 0; i < numMaps; ++i) {
            if (maps[i]) {
                totalReserve += maps[i]->size();
            }
        }
        if (totalReserve == 0) {
            return;
        }
        nrfw::U16Set uniq;
        uniq.reserve(totalReserve);
        size_t totalChars = 0;
        for (size_t i = 0; i < numMaps; ++i) {
            if (!maps[i]) {
                continue;
            }
            for (const auto& kv : *maps[i]) {
                size_t sep = kv.first.find(u'|');
                if (sep != std::u16string::npos && sep + 1 < kv.first.size()) {
                    std::u16string suf = kv.first.substr(sep + 1);
                    auto ins = uniq.insert(std::move(suf));
                    if (ins.second) {
                        totalChars += ins.first->size();
                    }
                }
            }
        }
        if (uniq.empty()) {
            return;
        }
        size_t cap = 16;
        while (cap < uniq.size() * 2) {
            cap <<= 1;
        }
        arena.reserve(totalChars);
        slots.assign(cap, FlatSlot{});
        mask = static_cast<uint32_t>(cap - 1);
        count = uniq.size();

        for (const auto& s : uniq) {
            uint32_t kOff = static_cast<uint32_t>(arena.size());
            uint32_t kLen = static_cast<uint32_t>(s.size());
            arena.insert(arena.end(), s.begin(), s.end());

            uint64_t h = HashU16(s.data(), kLen);
            uint32_t idx = static_cast<uint32_t>(h) & mask;
            while (slots[idx].hash != 0) {
                idx = (idx + 1u) & mask;
            }
            slots[idx] = FlatSlot{h, kOff, kLen, 0, 0, nullptr};
        }
    }

    void BuildSuffixSet(const nrfw::U16Map& namedMap) {
        const nrfw::U16Map* ptr = &namedMap;
        BuildSuffixSetFromNamedMaps(&ptr, 1);
    }
};

struct LocaleSnapshot {
    FlatU16Table byId;
    FlatU16Table textAssets;
    FlatU16Table byUiText;
    FlatU16Table byUiNamedText;
    FlatU16Table uiNamedSuffixes;
    size_t totalEntries = 0;
};

struct PatchSnapshot {
    std::string patchVersionUtf8;
    std::u16string patchVersionU16;
    LocaleSnapshot zhCn;
    LocaleSnapshot zhTw;
    FlatU16Table uiNamedSuffixesUnion;
    uint32_t minUiLen = 0;
    uint32_t maxUiLen = 0;
    bool uiAsciiOnly = true;
    uint64_t uiFirstCharMask[2] = {0, 0};
    uint64_t uiLenMask[2] = {0, 0};
    size_t totalEntries = 0;
    // Mutated ONLY on the Unity main thread for the currently active snapshot.
    std::vector<uintptr_t> cachedGcHandles;
};

struct TrackedTmpEntry {
    uintptr_t weakHandle = 0;
    std::u16string origText;
    std::u16string objName;
    std::u16string appliedText;
    bool isVersionWatermark = false;
};

struct PatchRuntimeState {
    std::wstring baseDir;
    std::wstring logPath;
    std::wstring processPath;
    std::vector<PatchSnapshot*> allSnapshots;
    std::unordered_map<void*, TrackedTmpEntry> trackedTmp;
    CRITICAL_SECTION hiddenMsgPatchCs;
    bool hiddenMsgPatchCsInit = false;
};

struct MinimalFixedFileInfo {
    DWORD dwSignature;
    DWORD dwStrucVersion;
    DWORD dwFileVersionMS;
    DWORD dwFileVersionLS;
};

// All globals MUST be trivial/POD (zero static C++ constructors/destructors, zero thread_local).
PatchRuntimeState* g_state = nullptr;

HMODULE g_selfModule = nullptr;
uintptr_t g_selfBase = 0;
uintptr_t g_selfEnd = 0;

HANDLE g_loaderThread = nullptr;
HANDLE g_reloadThread = nullptr;
HANDLE g_patchReadyEvent = nullptr;
PVOID g_vehHandle = nullptr;
LPTOP_LEVEL_EXCEPTION_FILTER g_prevExceptionFilter = nullptr;
volatile LONG g_vehLogCount = 0;
volatile LONG g_fatalLogCount = 0;
volatile LONG g_activeHookDepth = 0;
volatile LONG g_activeOrigDepth = 0;
volatile LONG g_inOrigPhase = 0;
const char* volatile g_lastHookTag = "none";

enum class PatchLoadStatus : LONG {
    Unknown = 0,
    Loaded = 1,
    MissingJson = 2,
    CorruptJson = 3,
    Oom = 4
};
volatile LONG g_patchLoadStatus = 0;
volatile LONG g_statusSummaryEmitted = 0;

char g_detectedBuildIdUtf8[32] = {};
char16_t g_detectedBuildIdU16[32] = {};
volatile size_t g_detectedBuildIdLen = 0;
volatile LONG g_watermarkLogCount = 0;

volatile LONG g_stopRequested = 0;
volatile LONG g_mhInitialized = 0;
volatile LONG g_il2cppInitDone = 0;
volatile LONG g_il2cppInitReady = 0;
volatile LONG g_mainThreadId = 0;
volatile LONG g_unityPlayerIatPatched = 0;
volatile LONG g_msgPumpIatPatched = 0;
volatile LONG g_msgPumpHookCount = 0;
volatile LONG g_msgPumpPeekWPatched = 0;
volatile LONG g_msgPumpPeekAPatched = 0;
volatile LONG g_msgPumpGetWPatched = 0;
volatile LONG64 g_lastFallbackProbeTick = 0;
volatile LONG64 g_fallbackReadySinceTick = 0;
volatile LONG g_fallbackNonMainTid = 0;
volatile LONG g_fallbackProbeTicks = 0;
volatile LONG g_fallbackLastAsmCount = 0;
volatile LONG g_fallbackLastHasForsaken = 0;

HMODULE g_gameAssemblyModule = nullptr;

HANDLE g_logFile = INVALID_HANDLE_VALUE;
SRWLOCK g_logLock = SRWLOCK_INIT;

SRWLOCK g_snapshotListLock = SRWLOCK_INIT;
PatchSnapshot* volatile g_activeSnapshot = nullptr;
PatchSnapshot* volatile g_stagedSnapshot = nullptr;
volatile LONG g_patchEntryTotal = 0;
volatile LONG g_enabled = 1;
volatile LONG g_reloadInFlight = 0;

Il2CppApi g_il2cpp = {};
User32Api g_user32 = {};
Il2CppDomain* g_domain = nullptr;
uintptr_t g_gaBase = 0;
uintptr_t g_gaEnd = 0;

enum class PatchLocale : uint8_t {
    None = 0,
    ZhCn = 1,
    ZhTw = 2
};

int32_t g_zhCnLang = -1;
int32_t g_zhTwLang = -1;
Il2CppClass* g_stringClass = nullptr;
Il2CppClass* g_localizedMsgClass = nullptr;
bool g_msgIsValueType = false;
int32_t g_msgValueSize = 0;
int32_t g_msgIdOffsetBoxed = -1;
int32_t g_msgIdOffsetUnboxed = -1;
int32_t g_msgEnglishOffsetBoxed = -1;
int32_t g_msgHiddenOffsetBoxed = -1;
volatile LONG g_hiddenBypassLogCount = 0;

const MethodInfo* g_sysGetMethod = nullptr;
using FnSysGet = Il2CppObject* (*)(const MethodInfo*);
FnSysGet g_sysGetPtr = nullptr;

const MethodInfo* g_getActiveLanguageMethod = nullptr;
bool g_getActiveLangIsStatic = false;
void* g_getActiveLangRawPtr = nullptr;
using FnGetActiveLangStatic = int32_t (*)(const MethodInfo*);
using FnGetActiveLangInst = int32_t (*)(void*, const MethodInfo*);

const MethodInfo* g_clearCachesMethod = nullptr;
bool g_clearCachesIsStatic = false;
const MethodInfo* g_refreshBindingsMethod = nullptr;
bool g_refreshBindingsIsStatic = false;

volatile LONG g_lastObservedLang = -1;

// UnityEngine.Object / TextMeshPro state
Il2CppClass* g_tmpTextClass = nullptr;
Il2CppClass* g_tmpUguiClass = nullptr;
int32_t g_unityObjCachedPtrOffset = -1;
int32_t g_tmpTextFieldOffset = -1;
const MethodInfo* g_objGetNameMethod = nullptr;
const MethodInfo* g_tmpSetTextMethod = nullptr;

using FnObjGetName = Il2CppString* (*)(void*, const MethodInfo*);
using FnTmpSetText = void (*)(void*, Il2CppString*, const MethodInfo*);
using FnTmpOnEnable = void (*)(void*, const MethodInfo*);
using FnTmpOnDestroy = void (*)(void*, const MethodInfo*);
using FnSysSetActiveLang = void (*)(void*, int32_t, const MethodInfo*);

FnObjGetName g_objGetNamePtr = nullptr;
FnTmpSetText g_origTmpSetText = nullptr;
FnTmpOnEnable g_origTmpOnEnable = nullptr;
FnTmpOnDestroy g_origTmpOnDestroy = nullptr;
FnSysSetActiveLang g_origSysSetActiveLang = nullptr;

SRWLOCK g_tmpTrackLock = SRWLOCK_INIT;
alignas(64) uint64_t g_trackedTmpBloom[4] = {0, 0, 0, 0};
volatile LONG g_trackedTmpCount = 0;
volatile LONG g_trackedTmpInsertOps = 0;
volatile LONG g_tmpHitLogCount = 0;
volatile LONG g_applyTmpThreadId = 0;

constexpr LONG kPendingRefreshBindings = 1;
constexpr LONG kPendingRefreshTmp = 2;
constexpr LONG kPendingRefreshTmpRelookup = 4;
constexpr LONG kPendingRefreshSwapSnapshot = 8;

HWND g_gameHwnd = nullptr;
WNDPROC g_origWndProc = nullptr;
volatile LONG g_wndProcAttached = 0;
volatile LONG g_wndProbeAttempts = 0;
volatile LONG64 g_lastWndProbeTick = 0;
volatile LONG64 g_lastWndVerifyTick = 0;
volatile LONG g_wndProbeInChain = 0;
volatile LONG g_wndOverlayChainLogged = 0;
volatile LONG g_pendingRefresh = 0;
volatile LONG g_pendingF8Log = 0;
volatile LONG g_inMainDrain = 0;

volatile LONG g_hitLogCount = 0;
volatile LONG g_missLogCount = 0;

// Bootstrap IAT hook originals
using FnLoadLibraryW = HMODULE(WINAPI*)(LPCWSTR);
using FnLoadLibraryExW = HMODULE(WINAPI*)(LPCWSTR, HANDLE, DWORD);
using FnLoadLibraryA = HMODULE(WINAPI*)(LPCSTR);
using FnLoadLibraryExA = HMODULE(WINAPI*)(LPCSTR, HANDLE, DWORD);
using FnGetProcAddress = FARPROC(WINAPI*)(HMODULE, LPCSTR);
using FnPeekMessageW = BOOL(WINAPI*)(LPMSG, HWND, UINT, UINT, UINT);
using FnPeekMessageA = BOOL(WINAPI*)(LPMSG, HWND, UINT, UINT, UINT);
using FnGetMessageW = BOOL(WINAPI*)(LPMSG, HWND, UINT, UINT);

FnLoadLibraryW g_origLoadLibraryW = nullptr;
FnLoadLibraryExW g_origLoadLibraryExW = nullptr;
FnLoadLibraryA g_origLoadLibraryA = nullptr;
FnLoadLibraryExA g_origLoadLibraryExA = nullptr;
FnGetProcAddress g_origGetProcAddress = nullptr;
FnPeekMessageW g_origPeekMessageW = nullptr;
FnPeekMessageA g_origPeekMessageA = nullptr;
FnGetMessageW g_origGetMessageW = nullptr;

using FnIl2CppInit = uintptr_t (*)(const char*);
using FnIl2CppInitUtf16 = uintptr_t (*)(const uint16_t*);
FnIl2CppInit g_origIl2CppInit = nullptr;
FnIl2CppInitUtf16 g_origIl2CppInitUtf16 = nullptr;

// Game hook originals
using FnMsgGetRawText0 = Il2CppString* (*)(void*, const MethodInfo*);
using FnMsgGetRawText1 = Il2CppString* (*)(void*, int32_t, const MethodInfo*);
using FnMsgGetRawTextStatic1 = Il2CppString* (*)(void*, const MethodInfo*);
using FnSysGetRawForCurrStatic = Il2CppString* (*)(void*, const MethodInfo*);
using FnSysGetRawForCurrStatic2 = Il2CppString* (*)(void*, int32_t, const MethodInfo*);
using FnSysGetRawForCurrInst = Il2CppString* (*)(void*, void*, const MethodInfo*);
using FnTextAssetGetText0 = Il2CppString* (*)(void*, const MethodInfo*);
using FnTextAssetGetText2 = Il2CppString* (*)(void*, int32_t, Il2CppString*, const MethodInfo*);
using FnSysFromLocalizedMessage = uint64_t (*)(void*, void*, const MethodInfo*);
using FnSysNodeToCommandsTranslation = uint64_t (*)(void*, void*, void*, void*, const MethodInfo*);
using FnMsgResolveText3 = Il2CppString* (*)(void*, int32_t, int32_t, Il2CppString*, const MethodInfo*);

FnMsgGetRawText0 g_origMsgGetRawText0 = nullptr;
FnMsgGetRawText1 g_origMsgGetRawText1 = nullptr;
FnMsgGetRawTextStatic1 g_origMsgGetRawTextStatic1 = nullptr;
FnSysGetRawForCurrStatic g_origSysGetRawForCurrStatic = nullptr;
FnSysGetRawForCurrStatic2 g_origSysGetRawForCurrStatic2 = nullptr;
FnSysGetRawForCurrInst g_origSysGetRawForCurrInst = nullptr;
FnTextAssetGetText0 g_origTextAssetGetText0 = nullptr;
FnTextAssetGetText2 g_origTextAssetGetText2 = nullptr;
FnSysFromLocalizedMessage g_origSysFromLocalizedMessage = nullptr;
FnSysNodeToCommandsTranslation g_origSysNodeToCommandsTranslation = nullptr;
FnMsgResolveText3 g_origMsgResolveText3 = nullptr;

// Forward declarations
void OnIl2CppInitializedOnMainThread(bool viaFallback);
bool InstallUnityPlayerMessagePumpIatHooks(HMODULE unityPlayerMod);
bool LoadFileBytes(const std::wstring& path, std::string& outBytes);

// ----------------------------------------------------------------------------
// Dynamic Path, String, & Logging Helpers
// ----------------------------------------------------------------------------

std::wstring GetModulePathDynamic(HMODULE mod) {
    DWORD cap = 512;
    std::wstring buf;
    for (;;) {
        buf.resize(cap);
        SetLastError(0);
        DWORD len = GetModuleFileNameW(mod, &buf[0], cap);
        if (len == 0) {
            return L"";
        }
        if (len < cap && GetLastError() != ERROR_INSUFFICIENT_BUFFER) {
            buf.resize(len);
            return buf;
        }
        if (cap >= 32768u) {
            return L"";
        }
        cap *= 2u;
        if (cap > 32768u) {
            cap = 32768u;
        }
    }
}

std::wstring GetEnvVarDynamic(const WCHAR* name) {
    DWORD needed = GetEnvironmentVariableW(name, nullptr, 0);
    if (needed == 0) {
        return L"";
    }
    std::wstring out(needed, L'\0');
    DWORD len = GetEnvironmentVariableW(name, &out[0], needed);
    if (len == 0 || len >= needed) {
        return L"";
    }
    out.resize(len);
    return out;
}

std::wstring GetTempDirDynamic() {
    DWORD needed = GetTempPathW(0, nullptr);
    if (needed == 0) {
        return L"";
    }
    std::wstring out(needed, L'\0');
    DWORD len = GetTempPathW(needed, &out[0]);
    if (len == 0 || len >= needed) {
        return L"";
    }
    out.resize(len);
    while (!out.empty() && (out.back() == L'\\' || out.back() == L'/')) {
        out.pop_back();
    }
    return out;
}

std::wstring ToWin32LongPath(const std::wstring& path) {
    if (path.size() < MAX_PATH) {
        return path;
    }
    if (path.rfind(L"\\\\?\\", 0) == 0 || path.rfind(L"\\\\.\\", 0) == 0) {
        return path;
    }
    if (path.size() >= 2 && path[0] == L'\\' && path[1] == L'\\') {
        return L"\\\\?\\UNC\\" + path.substr(2);
    }
    if (path.size() >= 2 && path[1] == L':') {
        return L"\\\\?\\" + path;
    }
    return path;
}

std::wstring DirNameOf(const std::wstring& path) {
    size_t pos = path.find_last_of(L"\\/");
    if (pos == std::wstring::npos) {
        return L"";
    }
    return path.substr(0, pos);
}

std::string WideToUtf8(std::wstring_view ws) {
    if (ws.empty()) {
        return "";
    }
    int needed = WideCharToMultiByte(
        CP_UTF8, 0, ws.data(), static_cast<int>(ws.size()), nullptr, 0, nullptr, nullptr);
    if (needed <= 0) {
        return "";
    }
    std::string out(static_cast<size_t>(needed), '\0');
    WideCharToMultiByte(
        CP_UTF8, 0, ws.data(), static_cast<int>(ws.size()), &out[0], needed, nullptr, nullptr);
    return out;
}

std::string Utf16ToUtf8Preview(const uint16_t* chars, int32_t len, int32_t maxChars = 48) {
    if (!chars || len <= 0) {
        return "";
    }
    int32_t take = len < maxChars ? len : maxChars;
    int needed = WideCharToMultiByte(
        CP_UTF8, 0, reinterpret_cast<const wchar_t*>(chars), take, nullptr, 0, nullptr, nullptr);
    if (needed <= 0) {
        return "";
    }
    std::string out(static_cast<size_t>(needed), '\0');
    WideCharToMultiByte(
        CP_UTF8, 0, reinterpret_cast<const wchar_t*>(chars), take, &out[0], needed, nullptr, nullptr);
    for (char& ch : out) {
        if (ch == '\r' || ch == '\n') {
            ch = ' ';
        }
    }
    return out;
}

void InitPaths(HMODULE selfModule) {
    if (!g_state) {
        return;
    }
    std::wstring selfPath = GetModulePathDynamic(selfModule);
    g_state->baseDir = DirNameOf(selfPath);
    if (g_state->baseDir.empty()) {
        DWORD needed = GetCurrentDirectoryW(0, nullptr);
        if (needed > 0) {
            std::wstring cwd(needed, L'\0');
            DWORD len = GetCurrentDirectoryW(needed, &cwd[0]);
            if (len > 0 && len < needed) {
                cwd.resize(len);
                g_state->baseDir = std::move(cwd);
            }
        }
    }
    g_state->processPath = GetModulePathDynamic(nullptr);
}

HANDLE TryCreateLogAt(const std::wstring& path) {
    if (path.empty()) {
        return INVALID_HANDLE_VALUE;
    }
    return CreateFileW(
        ToWin32LongPath(path).c_str(),
        GENERIC_WRITE,
        FILE_SHARE_READ | FILE_SHARE_WRITE,
        nullptr,
        CREATE_ALWAYS,
        FILE_ATTRIBUTE_NORMAL,
        nullptr);
}

void OpenLogFile() {
    if (!g_state) {
        return;
    }
    std::wstring chosen;
    HANDLE h = INVALID_HANDLE_VALUE;

    if (!g_state->baseDir.empty()) {
        std::wstring primary = g_state->baseDir + L"\\nrfw_zh_patch.log";
        h = TryCreateLogAt(primary);
        if (h != INVALID_HANDLE_VALUE) {
            chosen = primary;
        }
    }

    if (h == INVALID_HANDLE_VALUE) {
        std::wstring localAppData = GetEnvVarDynamic(L"LOCALAPPDATA");
        if (!localAppData.empty()) {
            std::wstring subDir = localAppData + L"\\NRFWChinesePatch";
            CreateDirectoryW(ToWin32LongPath(subDir).c_str(), nullptr);
            std::wstring fb1 = subDir + L"\\nrfw_zh_patch.log";
            h = TryCreateLogAt(fb1);
            if (h != INVALID_HANDLE_VALUE) {
                chosen = fb1;
            }
        }
    }

    if (h == INVALID_HANDLE_VALUE) {
        std::wstring tempDir = GetTempDirDynamic();
        if (!tempDir.empty()) {
            std::wstring fb2 = tempDir + L"\\nrfw_zh_patch.log";
            h = TryCreateLogAt(fb2);
            if (h != INVALID_HANDLE_VALUE) {
                chosen = fb2;
            }
        }
    }

    AcquireSRWLockExclusive(&g_logLock);
    g_state->logPath = std::move(chosen);
    __atomic_store_n(&g_logFile, h, __ATOMIC_RELEASE);
    ReleaseSRWLockExclusive(&g_logLock);
}

void FlushLogFile() {
    AcquireSRWLockExclusive(&g_logLock);
    if (g_logFile != INVALID_HANDLE_VALUE) {
        FlushFileBuffers(g_logFile);
    }
    ReleaseSRWLockExclusive(&g_logLock);
}

void LogLineInternal(bool flush, const char* fmt, va_list args) {
    char msg[1800];
    int mlen = vsnprintf(msg, sizeof(msg), fmt, args);
    if (mlen < 0) {
        return;
    }
    msg[sizeof(msg) - 1] = '\0';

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
    if (llen <= 0) {
        return;
    }
    if (llen >= static_cast<int>(sizeof(line))) {
        llen = static_cast<int>(sizeof(line)) - 1;
    }

    AcquireSRWLockExclusive(&g_logLock);
    if (g_logFile != INVALID_HANDLE_VALUE) {
        DWORD written = 0;
        WriteFile(g_logFile, line, static_cast<DWORD>(llen), &written, nullptr);
        if (flush) {
            FlushFileBuffers(g_logFile);
        }
    }
    ReleaseSRWLockExclusive(&g_logLock);
}

void LogLine(const char* fmt, ...) {
    va_list args;
    va_start(args, fmt);
    LogLineInternal(false, fmt, args);
    va_end(args);
}

void LogLineFlush(const char* fmt, ...) {
    va_list args;
    va_start(args, fmt);
    LogLineInternal(true, fmt, args);
    va_end(args);
}

bool StrIContains(const char* haystack, const char* needle) {
    if (!haystack || !needle) {
        return false;
    }
    size_t hlen = strlen(haystack);
    size_t nlen = strlen(needle);
    if (nlen == 0) {
        return true;
    }
    if (hlen < nlen) {
        return false;
    }
    for (size_t i = 0; i <= hlen - nlen; ++i) {
        if (_strnicmp(haystack + i, needle, nlen) == 0) {
            return true;
        }
    }
    return false;
}

bool GetModulePeRange(HMODULE mod, uintptr_t& outBase, uintptr_t& outEnd, uint32_t* outTimestamp = nullptr) {
    if (!mod) {
        return false;
    }
    const auto* base = reinterpret_cast<const uint8_t*>(mod);
    const auto* dos = reinterpret_cast<const IMAGE_DOS_HEADER*>(base);
    if (dos->e_magic != IMAGE_DOS_SIGNATURE || dos->e_lfanew <= 0 || dos->e_lfanew > 0x10000) {
        return false;
    }
    const auto* nt = reinterpret_cast<const IMAGE_NT_HEADERS64*>(base + dos->e_lfanew);
    if (nt->Signature != IMAGE_NT_SIGNATURE ||
        nt->OptionalHeader.Magic != IMAGE_NT_OPTIONAL_HDR64_MAGIC) {
        return false;
    }
    outBase = reinterpret_cast<uintptr_t>(mod);
    outEnd = outBase + nt->OptionalHeader.SizeOfImage;
    if (outTimestamp) {
        *outTimestamp = nt->FileHeader.TimeDateStamp;
    }
    return true;
}

// ----------------------------------------------------------------------------
// Non-intrusive VEH & Fatal Crash Attribution Logger (No Heap / No Locks)
// ----------------------------------------------------------------------------

struct ActiveHookScope {
    const char* prevTag = nullptr;
    LONG prevInOrig = 0;

    explicit ActiveHookScope(const char* tag) noexcept {
        InterlockedIncrement(&g_activeHookDepth);
        prevInOrig = __atomic_exchange_n(&g_inOrigPhase, 0, __ATOMIC_ACQ_REL);
        prevTag = __atomic_exchange_n(&g_lastHookTag, tag, __ATOMIC_ACQ_REL);
    }

    ~ActiveHookScope() {
        __atomic_store_n(&g_lastHookTag, prevTag ? prevTag : "none", __ATOMIC_RELEASE);
        __atomic_store_n(&g_inOrigPhase, prevInOrig, __ATOMIC_RELEASE);
        InterlockedDecrement(&g_activeHookDepth);
    }

    ActiveHookScope(const ActiveHookScope&) = delete;
    ActiveHookScope& operator=(const ActiveHookScope&) = delete;
};

struct OrigCallScope {
    const char* prevTag = nullptr;
    LONG prevInOrig = 0;

    explicit OrigCallScope(const char* origTag) noexcept {
        InterlockedIncrement(&g_activeOrigDepth);
        prevInOrig = __atomic_exchange_n(&g_inOrigPhase, 1, __ATOMIC_ACQ_REL);
        prevTag = __atomic_exchange_n(&g_lastHookTag, origTag, __ATOMIC_ACQ_REL);
    }

    ~OrigCallScope() {
        __atomic_store_n(&g_lastHookTag, prevTag ? prevTag : "none", __ATOMIC_RELEASE);
        __atomic_store_n(&g_inOrigPhase, prevInOrig, __ATOMIC_RELEASE);
        InterlockedDecrement(&g_activeOrigDepth);
    }

    OrigCallScope(const OrigCallScope&) = delete;
    OrigCallScope& operator=(const OrigCallScope&) = delete;
};

void VehAppendStr(char* buf, size_t cap, size_t& pos, const char* s) {
    if (!s) {
        s = "(null)";
    }
    while (*s && pos + 1 < cap) {
        buf[pos++] = *s++;
    }
}

void VehAppendHex64(char* buf, size_t cap, size_t& pos, uint64_t v) {
    static const char kHex[] = "0123456789ABCDEF";
    char tmp[16];
    int n = 0;
    do {
        tmp[n++] = kHex[v & 0xFu];
        v >>= 4;
    } while (v != 0 && n < 16);
    VehAppendStr(buf, cap, pos, "0x");
    while (n > 0 && pos + 1 < cap) {
        buf[pos++] = tmp[--n];
    }
}

void VehAppendDec64(char* buf, size_t cap, size_t& pos, int64_t v) {
    if (v < 0) {
        if (pos + 1 < cap) {
            buf[pos++] = '-';
        }
        uint64_t mag = static_cast<uint64_t>(-(v + 1)) + 1ULL;
        char tmp[24];
        int n = 0;
        do {
            tmp[n++] = static_cast<char>('0' + (mag % 10ULL));
            mag /= 10ULL;
        } while (mag != 0 && n < 24);
        while (n > 0 && pos + 1 < cap) {
            buf[pos++] = tmp[--n];
        }
        return;
    }
    uint64_t u = static_cast<uint64_t>(v);
    char tmp[24];
    int n = 0;
    do {
        tmp[n++] = static_cast<char>('0' + (u % 10ULL));
        u /= 10ULL;
    } while (u != 0 && n < 24);
    while (n > 0 && pos + 1 < cap) {
        buf[pos++] = tmp[--n];
    }
}

LONG CALLBACK VectoredCrashLogger(EXCEPTION_POINTERS* ep) {
    if (!ep || !ep->ExceptionRecord) {
        return EXCEPTION_CONTINUE_SEARCH;
    }
    DWORD code = ep->ExceptionRecord->ExceptionCode;
    if (code != STATUS_ACCESS_VIOLATION &&
        code != STATUS_ILLEGAL_INSTRUCTION &&
        code != STATUS_STACK_OVERFLOW &&
        code != STATUS_INTEGER_DIVIDE_BY_ZERO) {
        return EXCEPTION_CONTINUE_SEARCH;
    }

    if (__atomic_load_n(&g_vehLogCount, __ATOMIC_RELAXED) >= 16) {
        return EXCEPTION_CONTINUE_SEARCH;
    }
    LONG hit = InterlockedIncrement(&g_vehLogCount);
    if (hit > 16) {
        return EXCEPTION_CONTINUE_SEARCH;
    }

    HANDLE hLog = __atomic_load_n(&g_logFile, __ATOMIC_ACQUIRE);
    if (hLog == INVALID_HANDLE_VALUE) {
        return EXCEPTION_CONTINUE_SEARCH;
    }

    uintptr_t excAddr = reinterpret_cast<uintptr_t>(ep->ExceptionRecord->ExceptionAddress);
    uintptr_t rip = ep->ContextRecord ? static_cast<uintptr_t>(ep->ContextRecord->Rip) : 0;
    uintptr_t rsp = ep->ContextRecord ? static_cast<uintptr_t>(ep->ContextRecord->Rsp) : 0;
    int inSelf = (g_selfBase != 0 && excAddr >= g_selfBase && excAddr < g_selfEnd) ? 1 : 0;
    int inGa = (g_gaBase != 0 && excAddr >= g_gaBase && excAddr < g_gaEnd) ? 1 : 0;
    LONG hookDepth = __atomic_load_n(&g_activeHookDepth, __ATOMIC_RELAXED);
    LONG inOrig = __atomic_load_n(&g_inOrigPhase, __ATOMIC_RELAXED);
    const char* lastHook = __atomic_load_n(&g_lastHookTag, __ATOMIC_ACQUIRE);

    char buf[448];
    size_t pos = 0;
    VehAppendStr(buf, sizeof(buf), pos, "[VEH] code=");
    VehAppendHex64(buf, sizeof(buf), pos, code);
    VehAppendStr(buf, sizeof(buf), pos, " addr=");
    VehAppendHex64(buf, sizeof(buf), pos, excAddr);
    VehAppendStr(buf, sizeof(buf), pos, " rip=");
    VehAppendHex64(buf, sizeof(buf), pos, rip);
    VehAppendStr(buf, sizeof(buf), pos, " rsp=");
    VehAppendHex64(buf, sizeof(buf), pos, rsp);
    VehAppendStr(buf, sizeof(buf), pos, " tid=");
    VehAppendDec64(buf, sizeof(buf), pos, static_cast<int64_t>(GetCurrentThreadId()));
    VehAppendStr(buf, sizeof(buf), pos, inSelf ? " inSelf=1" : " inSelf=0");
    VehAppendStr(buf, sizeof(buf), pos, inGa ? " inGA=1" : " inGA=0");
    VehAppendStr(buf, sizeof(buf), pos, " depth=");
    VehAppendDec64(buf, sizeof(buf), pos, hookDepth);
    VehAppendStr(buf, sizeof(buf), pos, inOrig ? " inOrig=1" : " inOrig=0");
    VehAppendStr(buf, sizeof(buf), pos, " lastHook=");
    VehAppendStr(buf, sizeof(buf), pos, lastHook ? lastHook : "none");
    VehAppendStr(buf, sizeof(buf), pos, "\r\n");

    DWORD written = 0;
    WriteFile(hLog, buf, static_cast<DWORD>(pos), &written, nullptr);
    FlushFileBuffers(hLog);
    return EXCEPTION_CONTINUE_SEARCH;
}

LONG WINAPI UnhandledCrashLogger(EXCEPTION_POINTERS* ep) {
    LONG fatalHit = InterlockedIncrement(&g_fatalLogCount);
    HANDLE hLog = __atomic_load_n(&g_logFile, __ATOMIC_ACQUIRE);
    if (fatalHit <= 4 && hLog != INVALID_HANDLE_VALUE && ep && ep->ExceptionRecord) {
        DWORD code = ep->ExceptionRecord->ExceptionCode;
        uintptr_t excAddr = reinterpret_cast<uintptr_t>(ep->ExceptionRecord->ExceptionAddress);
        uintptr_t rip = ep->ContextRecord ? static_cast<uintptr_t>(ep->ContextRecord->Rip) : 0;
        uintptr_t rsp = ep->ContextRecord ? static_cast<uintptr_t>(ep->ContextRecord->Rsp) : 0;
        int inSelf = (g_selfBase != 0 && excAddr >= g_selfBase && excAddr < g_selfEnd) ? 1 : 0;
        int inGa = (g_gaBase != 0 && excAddr >= g_gaBase && excAddr < g_gaEnd) ? 1 : 0;
        LONG hookDepth = __atomic_load_n(&g_activeHookDepth, __ATOMIC_RELAXED);
        LONG origDepth = __atomic_load_n(&g_activeOrigDepth, __ATOMIC_RELAXED);
        LONG inOrig = __atomic_load_n(&g_inOrigPhase, __ATOMIC_RELAXED);
        const char* lastHook = __atomic_load_n(&g_lastHookTag, __ATOMIC_ACQUIRE);

        char modNameUtf8[128] = "unknown";
        uintptr_t modRva = 0;
        bool hasModRva = false;
        if (excAddr == 0) {
            modNameUtf8[0] = 'n';
            modNameUtf8[1] = 'u';
            modNameUtf8[2] = 'l';
            modNameUtf8[3] = 'l';
            modNameUtf8[4] = '\0';
        } else {
            HMODULE faultMod = nullptr;
            if (GetModuleHandleExW(
                    GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                    reinterpret_cast<LPCWSTR>(excAddr),
                    &faultMod) &&
                faultMod != nullptr) {
                uintptr_t modBase = reinterpret_cast<uintptr_t>(faultMod);
                if (excAddr >= modBase) {
                    modRva = excAddr - modBase;
                    hasModRva = true;
                }
                WCHAR modPath[MAX_PATH] = {};
                DWORD pathLen = GetModuleFileNameW(faultMod, modPath, MAX_PATH);
                if (pathLen > 0) {
                    if (pathLen >= MAX_PATH) {
                        pathLen = MAX_PATH - 1;
                    }
                    modPath[pathLen] = L'\0';
                    const WCHAR* baseName = modPath;
                    for (DWORD i = pathLen; i > 0; --i) {
                        if (modPath[i - 1] == L'\\' || modPath[i - 1] == L'/') {
                            baseName = modPath + i;
                            break;
                        }
                    }
                    int ulen = WideCharToMultiByte(
                        CP_UTF8, 0, baseName, -1, modNameUtf8, sizeof(modNameUtf8), nullptr, nullptr);
                    if (ulen <= 0) {
                        modNameUtf8[0] = '?';
                        modNameUtf8[1] = '\0';
                    }
                    modNameUtf8[sizeof(modNameUtf8) - 1] = '\0';
                }
            }
        }

        char buf[640];
        size_t pos = 0;
        VehAppendStr(buf, sizeof(buf), pos, "[FATAL] code=");
        VehAppendHex64(buf, sizeof(buf), pos, code);
        VehAppendStr(buf, sizeof(buf), pos, " addr=");
        VehAppendHex64(buf, sizeof(buf), pos, excAddr);
        VehAppendStr(buf, sizeof(buf), pos, " mod=");
        VehAppendStr(buf, sizeof(buf), pos, modNameUtf8);
        if (hasModRva) {
            VehAppendStr(buf, sizeof(buf), pos, "+");
            VehAppendHex64(buf, sizeof(buf), pos, modRva);
        }
        VehAppendStr(buf, sizeof(buf), pos, " rip=");
        VehAppendHex64(buf, sizeof(buf), pos, rip);
        VehAppendStr(buf, sizeof(buf), pos, " rsp=");
        VehAppendHex64(buf, sizeof(buf), pos, rsp);
        VehAppendStr(buf, sizeof(buf), pos, " tid=");
        VehAppendDec64(buf, sizeof(buf), pos, static_cast<int64_t>(GetCurrentThreadId()));
        VehAppendStr(buf, sizeof(buf), pos, inSelf ? " inSelf=1" : " inSelf=0");
        VehAppendStr(buf, sizeof(buf), pos, inGa ? " inGA=1" : " inGA=0");
        VehAppendStr(buf, sizeof(buf), pos, " activeHookDepth=");
        VehAppendDec64(buf, sizeof(buf), pos, hookDepth);
        VehAppendStr(buf, sizeof(buf), pos, " activeOrigDepth=");
        VehAppendDec64(buf, sizeof(buf), pos, origDepth);
        VehAppendStr(buf, sizeof(buf), pos, inOrig ? " inOrig=1" : " inOrig=0");
        VehAppendStr(buf, sizeof(buf), pos, " lastHook=");
        VehAppendStr(buf, sizeof(buf), pos, lastHook ? lastHook : "none");
        VehAppendStr(buf, sizeof(buf), pos, "\r\n");

        DWORD written = 0;
        WriteFile(hLog, buf, static_cast<DWORD>(pos), &written, nullptr);
        FlushFileBuffers(hLog);
    }

    LPTOP_LEVEL_EXCEPTION_FILTER prev = __atomic_load_n(&g_prevExceptionFilter, __ATOMIC_ACQUIRE);
    if (prev && prev != UnhandledCrashLogger) {
        return prev(ep);
    }
    return EXCEPTION_CONTINUE_SEARCH;
}

// ----------------------------------------------------------------------------
// Startup Diagnostics & JSON Patch Loader (Pure Win32)
// ----------------------------------------------------------------------------

bool PathExists(const std::wstring& path) {
    if (path.empty()) {
        return false;
    }
    DWORD attrs = GetFileAttributesW(ToWin32LongPath(path).c_str());
    return attrs != INVALID_FILE_ATTRIBUTES;
}

bool FileExists(const std::wstring& path) {
    if (path.empty()) {
        return false;
    }
    DWORD attrs = GetFileAttributesW(ToWin32LongPath(path).c_str());
    return attrs != INVALID_FILE_ATTRIBUTES && (attrs & FILE_ATTRIBUTE_DIRECTORY) == 0;
}

std::string GetFallbackDisplayVersionUtf8() {
    std::string_view sv(kProxyVersion);
    constexpr std::string_view kSuffix = "-standalone";
    if (sv.size() > kSuffix.size() &&
        sv.substr(sv.size() - kSuffix.size()) == kSuffix) {
        sv.remove_suffix(kSuffix.size());
    }
    return std::string(sv);
}

void EmitPatchStatusFailureOnce(const char* cnReasonFmt, ...) {
    if (InterlockedCompareExchange(&g_statusSummaryEmitted, 1, 0) != 0) {
        return;
    }
    char reason[1200];
    va_list args;
    va_start(args, cnReasonFmt);
    int rlen = vsnprintf(reason, sizeof(reason), cnReasonFmt, args);
    va_end(args);
    if (rlen < 0) {
        reason[0] = '\0';
    } else {
        reason[sizeof(reason) - 1] = '\0';
    }
    LogLineFlush(
        "\u3010\u6C49\u5316\u8865\u4E01\u72B6\u6001\uFF1A\u672A\u751F\u6548\u3011Proxy=%s BuildID=%s \u539F\u56E0\uFF1A%s",
        kProxyVersion,
        g_detectedBuildIdUtf8[0] ? g_detectedBuildIdUtf8 : "unknown",
        reason);
}

void CheckAndLogMelonLoaderConflicts() {
    if (!g_state || g_state->baseDir.empty()) {
        return;
    }
    bool hasMelonDir = PathExists(g_state->baseDir + L"\\MelonLoader");
    bool hasWinmm = FileExists(g_state->baseDir + L"\\winmm.dll");
    bool hasMelonMod = PathExists(g_state->baseDir + L"\\Mods\\NRFWChinesePatch.dll");
    if (hasMelonMod) {
        LogLineFlush(
            "[Conflict] WARNING: Detected legacy Mods\\NRFWChinesePatch.dll alongside standalone version.dll (MelonLoader=%d, winmm.dll=%d)!",
            hasMelonDir ? 1 : 0,
            hasWinmm ? 1 : 0);
        LogLineFlush(
            "\u3010\u51B2\u7A81\u8B66\u544A\u3011\u68C0\u6D4B\u5230\u6E38\u620F\u76EE\u5F55\u4E2D\u5B58\u5728\u65E7\u7248 Mods\\NRFWChinesePatch.dll\uFF01"
            "\u72EC\u7ACB\u7248 version.dll \u73B0\u5DF2\u539F\u751F\u652F\u6301\u4E0E MelonLoader \u5171\u5B58\uFF0C\u4F46\u8BF7\u5220\u9664\u65E7\u7248 Mods\\NRFWChinesePatch.dll \u4EE5\u907F\u514D\u91CD\u590D\u62E6\u622A\uFF08\u65E0\u9700\u5378\u8F7D MelonLoader \u53CA\u5176\u4ED6 Mod\uFF09\u3002");
    } else if (hasMelonDir || hasWinmm) {
        LogLineFlush(
            "[Coexist] Detected MelonLoader/proxy environment (MelonLoader=%d, winmm.dll=%d); standalone version.dll coexistence fallback active.",
            hasMelonDir ? 1 : 0,
            hasWinmm ? 1 : 0);
    }
}

void LogStartupMetadata() {
    if (!g_state) {
        return;
    }
    DWORD pid = GetCurrentProcessId();
    std::string procUtf8 = WideToUtf8(g_state->processPath);
    std::string logUtf8 = WideToUtf8(g_state->logPath);
    LogLineFlush("=== NRFW Open Beta Standalone ZH Proxy (%s) ===", kProxyVersion);
    LogLine("[Env] PID=%lu Process=\"%s\" Log=\"%s\"",
            static_cast<unsigned long>(pid),
            procUtf8.c_str(),
            logUtf8.c_str());

    HMODULE ntdll = GetModuleHandleW(L"ntdll.dll");
    if (ntdll) {
        using FnWineGetVersion = const char* (*)(void);
        auto wineGetVer = reinterpret_cast<FnWineGetVersion>(GetProcAddress(ntdll, "wine_get_version"));
        if (wineGetVer) {
            const char* wv = wineGetVer();
            std::wstring sdEnv = GetEnvVarDynamic(L"SteamDeck");
            std::wstring compatEnv = GetEnvVarDynamic(L"STEAM_COMPAT_DATA_PATH");
            std::string sdUtf8 = WideToUtf8(sdEnv);
            LogLine("[Env] Wine/Proton detected: version=\"%s\" SteamDeck=\"%s\" hasCompatPath=%d",
                    wv ? wv : "?",
                    sdUtf8.empty() ? "" : sdUtf8.c_str(),
                    compatEnv.empty() ? 0 : 1);
        } else {
            LogLine("[Env] Runtime: Native Windows");
        }

        using FnRtlGetVersion = LONG(WINAPI*)(OSVERSIONINFOW*);
        auto rtlGetVersion = reinterpret_cast<FnRtlGetVersion>(GetProcAddress(ntdll, "RtlGetVersion"));
        if (rtlGetVersion) {
            OSVERSIONINFOW ovi{};
            ovi.dwOSVersionInfoSize = sizeof(ovi);
            if (rtlGetVersion(&ovi) == 0) {
                LogLine("[Env] Windows %lu.%lu Build %lu",
                        static_cast<unsigned long>(ovi.dwMajorVersion),
                        static_cast<unsigned long>(ovi.dwMinorVersion),
                        static_cast<unsigned long>(ovi.dwBuildNumber));
            }
        }
    }

    if (!g_state->baseDir.empty()) {
        std::string bvBytes;
        const bool loadedBv =
            LoadFileBytes(g_state->baseDir + L"\\NoRestForTheWicked_Data\\StreamingAssets\\build_version.json", bvBytes) ||
            LoadFileBytes(g_state->baseDir + L"\\build_version.json", bvBytes);
        if (loadedBv && !bvBytes.empty() && bvBytes.size() <= 4096) {
            std::string preview;
            preview.reserve(bvBytes.size() < 240 ? bvBytes.size() : 240);
            bool prevSpace = false;
            for (char c : bvBytes) {
                char outCh = (c == '\r' || c == '\n' || c == '\t') ? ' ' : c;
                if (outCh == ' ') {
                    if (prevSpace) {
                        continue;
                    }
                    prevSpace = true;
                } else {
                    prevSpace = false;
                }
                preview.push_back(outCh);
                if (preview.size() >= 240) {
                    break;
                }
            }
            LogLine("[Env] build_version.json: %s", preview.c_str());

            std::string parsedBuildId;
            if (nrfw::ParseBuildVersionBuildId(bvBytes.data(), bvBytes.size(), parsedBuildId) &&
                !parsedBuildId.empty() && parsedBuildId.size() < sizeof(g_detectedBuildIdUtf8)) {
                for (size_t i = 0; i < parsedBuildId.size(); ++i) {
                    g_detectedBuildIdUtf8[i] = parsedBuildId[i];
                    g_detectedBuildIdU16[i] = static_cast<char16_t>(static_cast<uint8_t>(parsedBuildId[i]));
                }
                g_detectedBuildIdUtf8[parsedBuildId.size()] = '\0';
                g_detectedBuildIdU16[parsedBuildId.size()] = u'\0';
                __atomic_store_n(&g_detectedBuildIdLen, parsedBuildId.size(), __ATOMIC_RELEASE);
                LogLine("[Env] Detected BuildID=%s", g_detectedBuildIdUtf8);
            } else {
                LogLine("[Env] BuildID not detected in build_version.json (version watermark disabled)");
            }
        } else {
            LogLine("[Env] build_version.json not found or invalid (version watermark disabled)");
        }
        CheckAndLogMelonLoaderConflicts();
    }

    HMODULE up = GetModuleHandleW(L"UnityPlayer.dll");
    if (up) {
        std::wstring upPath = GetModulePathDynamic(up);
        if (!upPath.empty()) {
            using FnGetVerSizeW = DWORD(WINAPI*)(LPCWSTR, LPDWORD);
            using FnGetVerW = BOOL(WINAPI*)(LPCWSTR, DWORD, DWORD, LPVOID);
            using FnVerQueryW = BOOL(WINAPI*)(LPCVOID, LPCWSTR, LPVOID*, PUINT);

            FnGetVerSizeW pGetSize = nullptr;
            FnGetVerW pGetInfo = nullptr;
            FnVerQueryW pQuery = nullptr;
            if (g_selfModule) {
                pGetSize = reinterpret_cast<FnGetVerSizeW>(GetProcAddress(g_selfModule, "GetFileVersionInfoSizeW"));
                pGetInfo = reinterpret_cast<FnGetVerW>(GetProcAddress(g_selfModule, "GetFileVersionInfoW"));
                pQuery = reinterpret_cast<FnVerQueryW>(GetProcAddress(g_selfModule, "VerQueryValueW"));
            }
            if (pGetSize && pGetInfo && pQuery) {
                DWORD dummy = 0;
                DWORD sz = pGetSize(upPath.c_str(), &dummy);
                if (sz > 0 && sz <= 1024u * 1024u) {
                    std::vector<uint8_t> buf(sz);
                    if (pGetInfo(upPath.c_str(), 0, sz, buf.data())) {
                        void* val = nullptr;
                        UINT valLen = 0;
                        if (pQuery(buf.data(), L"\\", &val, &valLen) &&
                            val && valLen >= sizeof(MinimalFixedFileInfo)) {
                            const auto* ffi = reinterpret_cast<const MinimalFixedFileInfo*>(val);
                            if (ffi->dwSignature == 0xFEEF04BDu) {
                                LogLine("[Env] UnityPlayer.dll FileVersion=%u.%u.%u.%u",
                                        static_cast<unsigned>(HIWORD(ffi->dwFileVersionMS)),
                                        static_cast<unsigned>(LOWORD(ffi->dwFileVersionMS)),
                                        static_cast<unsigned>(HIWORD(ffi->dwFileVersionLS)),
                                        static_cast<unsigned>(LOWORD(ffi->dwFileVersionLS)));
                            }
                        }
                    }
                }
            }
        }
    }
    LogLine("[Window] Bootstrap message-pump IAT status: patched=%ld hooks=%ld (PeekMessageW=%ld PeekMessageA=%ld GetMessageW=%ld)",
            __atomic_load_n(&g_msgPumpIatPatched, __ATOMIC_ACQUIRE),
            __atomic_load_n(&g_msgPumpHookCount, __ATOMIC_ACQUIRE),
            __atomic_load_n(&g_msgPumpPeekWPatched, __ATOMIC_ACQUIRE),
            __atomic_load_n(&g_msgPumpPeekAPatched, __ATOMIC_ACQUIRE),
            __atomic_load_n(&g_msgPumpGetWPatched, __ATOMIC_ACQUIRE));
    FlushLogFile();
}

bool LoadFileBytes(const std::wstring& path, std::string& outBytes) {
    HANDLE f = CreateFileW(
        ToWin32LongPath(path).c_str(),
        GENERIC_READ,
        FILE_SHARE_READ | FILE_SHARE_WRITE,
        nullptr,
        OPEN_EXISTING,
        FILE_ATTRIBUTE_NORMAL,
        nullptr);
    if (f == INVALID_HANDLE_VALUE) {
        return false;
    }
    LARGE_INTEGER sz{};
    if (!GetFileSizeEx(f, &sz) || sz.QuadPart <= 0 || sz.QuadPart > 128LL * 1024LL * 1024LL) {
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

void BuildLocaleSnapshot(
    LocaleSnapshot& out,
    const nrfw::U16Map& byId,
    const nrfw::U16Map& textAssets,
    const nrfw::U16Map& byUiText,
    const nrfw::U16Map& byUiNamedText) {
    out.byId.BuildFromMap(byId);
    out.textAssets.BuildFromMap(textAssets);
    out.byUiText.BuildFromMap(byUiText);
    out.byUiNamedText.BuildFromMap(byUiNamedText);
    out.uiNamedSuffixes.BuildSuffixSet(byUiNamedText);
    out.totalEntries = out.byId.count + out.textAssets.count +
                       out.byUiText.count + out.byUiNamedText.count;
}

PatchSnapshot* BuildPatchSnapshot(const nrfw::PatchTables& parsed) {
    auto* snap = new (std::nothrow) PatchSnapshot();
    if (!snap) {
        return nullptr;
    }

    BuildLocaleSnapshot(snap->zhCn, parsed.byId, parsed.textAssets, parsed.byUiText, parsed.byUiNamedText);
    BuildLocaleSnapshot(snap->zhTw, parsed.zhTw.byId, parsed.zhTw.textAssets, parsed.zhTw.byUiText, parsed.zhTw.byUiNamedText);
    const nrfw::U16Map* namedMaps[2] = {&parsed.byUiNamedText, &parsed.zhTw.byUiNamedText};
    snap->uiNamedSuffixesUnion.BuildSuffixSetFromNamedMaps(namedMaps, 2);

    size_t minUiLen = 0;
    size_t maxUiLen = 0;
    bool asciiOnly = true;

    auto accountText = [&](std::u16string_view sv) {
        if (sv.empty()) {
            return;
        }
        if (minUiLen == 0 || sv.size() < minUiLen) {
            minUiLen = sv.size();
        }
        if (sv.size() > maxUiLen) {
            maxUiLen = sv.size();
        }
        if (sv.size() < 128u) {
            snap->uiLenMask[sv.size() >> 6] |= (1ULL << (sv.size() & 63u));
        }
        char16_t c0 = sv[0];
        if (c0 < 0x80u) {
            snap->uiFirstCharMask[c0 >> 6] |= (1ULL << (c0 & 63u));
        }
        if (c0 >= 0x80u || (c0 >= u'0' && c0 <= u'9')) {
            asciiOnly = false;
        }
    };

    auto accountUiMaps = [&](const nrfw::U16Map& byUiText, const nrfw::U16Map& byUiNamedText) {
        for (const auto& kv : byUiText) {
            accountText(kv.first);
        }
        for (const auto& kv : byUiNamedText) {
            size_t sep = kv.first.find(u'|');
            if (sep != std::u16string::npos && sep + 1 < kv.first.size()) {
                accountText(std::u16string_view(kv.first).substr(sep + 1));
            }
        }
    };

    accountUiMaps(parsed.byUiText, parsed.byUiNamedText);
    accountUiMaps(parsed.zhTw.byUiText, parsed.zhTw.byUiNamedText);

    snap->minUiLen = static_cast<uint32_t>(minUiLen > 0xFFFFFFFFu ? 0xFFFFFFFFu : minUiLen);
    snap->maxUiLen = static_cast<uint32_t>(maxUiLen > 0xFFFFFFFFu ? 0xFFFFFFFFu : maxUiLen);
    snap->uiAsciiOnly = asciiOnly;
    snap->totalEntries = snap->zhCn.totalEntries + snap->zhTw.totalEntries;

    bool hasJsonVer = false;
    for (char c : parsed.patchVersion) {
        if (c != ' ' && c != '\t' && c != '\r' && c != '\n') {
            hasJsonVer = true;
            break;
        }
    }
    snap->patchVersionUtf8 = hasJsonVer ? parsed.patchVersion : GetFallbackDisplayVersionUtf8();
    nrfw::detail::Utf8ToUtf16(snap->patchVersionUtf8, snap->patchVersionU16);
    return snap;
}

bool LoadPatchFromDisk(bool publishImmediately) {
    if (!g_state || g_state->baseDir.empty()) {
        return false;
    }
    std::wstring deltaPath = g_state->baseDir + L"\\runtime_patch_delta.json";
    std::wstring fullPath = g_state->baseDir + L"\\runtime_patch.json";

    std::string jsonBytes;
    const char* usedLabel = "runtime_patch_delta.json";
    if (!LoadFileBytes(deltaPath, jsonBytes)) {
        usedLabel = "runtime_patch.json";
        if (!LoadFileBytes(fullPath, jsonBytes)) {
            if (publishImmediately) {
                __atomic_store_n(&g_patchLoadStatus, static_cast<LONG>(PatchLoadStatus::MissingJson), __ATOMIC_RELEASE);
                EmitPatchStatusFailureOnce(
                    "\u672A\u5728\u6E38\u620F\u6839\u76EE\u5F55\u627E\u5230 runtime_patch_delta.json\uFF08\u8BF7\u786E\u8BA4\u4E0E version.dll \u4E00\u540C\u653E\u5728 NoRestForTheWicked.exe \u540C\u7EA7\u76EE\u5F55\uFF0C\u5207\u52FF\u653E\u8FDB NoRestForTheWicked_Data \u91CC\uFF09\u3002");
            }
            LogLineFlush("[Patch] WARNING: Failed to read runtime_patch_delta.json or runtime_patch.json beside version.dll");
            return false;
        }
    }

    nrfw::PatchTables parsed;
    if (!nrfw::ParseRuntimePatchJson(jsonBytes.data(), jsonBytes.size(), parsed)) {
        if (publishImmediately) {
            __atomic_store_n(&g_patchLoadStatus, static_cast<LONG>(PatchLoadStatus::CorruptJson), __ATOMIC_RELEASE);
            EmitPatchStatusFailureOnce(
                "%s \u6587\u4EF6\u635F\u574F\u6216 JSON \u683C\u5F0F\u65E0\u6548\uFF0C\u8BF7\u91CD\u65B0\u4E0B\u8F7D\u8986\u76D6\u3002",
                usedLabel);
        }
        LogLineFlush("[Patch] WARNING: Failed to parse JSON from %s (size=%zu)", usedLabel, jsonBytes.size());
        return false;
    }

    PatchSnapshot* snap = BuildPatchSnapshot(parsed);
    if (!snap) {
        if (publishImmediately) {
            __atomic_store_n(&g_patchLoadStatus, static_cast<LONG>(PatchLoadStatus::Oom), __ATOMIC_RELEASE);
            EmitPatchStatusFailureOnce("\u6784\u5EFA\u8865\u4E01\u5FEB\u7167\u65F6\u5185\u5B58\u4E0D\u8DB3\u3002");
        }
        LogLineFlush("[Patch] WARNING: Out of memory building PatchSnapshot");
        return false;
    }

    AcquireSRWLockExclusive(&g_snapshotListLock);
    g_state->allSnapshots.push_back(snap);
    ReleaseSRWLockExclusive(&g_snapshotListLock);

    if (publishImmediately) {
        __atomic_store_n(&g_activeSnapshot, snap, __ATOMIC_RELEASE);
        __atomic_store_n(
            &g_patchEntryTotal,
            static_cast<LONG>(snap->totalEntries > 0x7FFFFFFFull ? 0x7FFFFFFFull : snap->totalEntries),
            __ATOMIC_RELEASE);
        __atomic_store_n(&g_patchLoadStatus, static_cast<LONG>(PatchLoadStatus::Loaded), __ATOMIC_RELEASE);
    } else {
        __atomic_store_n(&g_stagedSnapshot, snap, __ATOMIC_RELEASE);
    }

    const char* dataTag = parsed.patchVersion.empty() ? "fallback" : "json";
    LogLineFlush(
        "[Patch] %s %s (Proxy=%s Data=%s [%s]): zh_cn(by_id=%zu, text_assets=%zu, by_ui_text=%zu, by_ui_named_text=%zu) "
        "zh_tw(by_id=%zu, text_assets=%zu, by_ui_text=%zu, by_ui_named_text=%zu)",
        publishImmediately ? "Loaded" : "Reloaded",
        usedLabel,
        kProxyVersion,
        snap->patchVersionUtf8.c_str(),
        dataTag,
        snap->zhCn.byId.count, snap->zhCn.textAssets.count,
        snap->zhCn.byUiText.count, snap->zhCn.byUiNamedText.count,
        snap->zhTw.byId.count, snap->zhTw.textAssets.count,
        snap->zhTw.byUiText.count, snap->zhTw.byUiNamedText.count);
    return true;
}

void TryLoadChainedDll() {
    if (!g_state || g_state->baseDir.empty() ||
        __atomic_load_n(&g_stopRequested, __ATOMIC_RELAXED) != 0) {
        return;
    }
    std::wstring chainPath = g_state->baseDir + L"\\version_chain.dll";
    if (!FileExists(chainPath)) {
        return;
    }
    std::wstring longChainPath = ToWin32LongPath(chainPath);
    SetLastError(0);
    HMODULE chained = LoadLibraryW(longChainPath.c_str());
    if (chained == g_selfModule) {
        LogLineFlush("[Chain] WARNING: version_chain.dll resolved to self module; unloading duplicate handle");
        FreeLibrary(chained);
        return;
    }
    if (chained) {
        LogLineFlush("[Chain] Loaded version_chain.dll (%p)", chained);
    } else {
        DWORD err = GetLastError();
        LogLineFlush("[Chain] WARNING: Failed to load version_chain.dll (err=%lu)",
                     static_cast<unsigned long>(err));
    }
}

DWORD WINAPI JsonLoaderThread(LPVOID) {
    InitPaths(g_selfModule);
    OpenLogFile();
    LogStartupMetadata();
    LoadPatchFromDisk(true);
    if (g_patchReadyEvent) {
        SetEvent(g_patchReadyEvent);
    }
    TryLoadChainedDll();

    ULONGLONG watchStart = GetTickCount64();
    bool logged15s = false;
    bool logged60s = false;
    bool logged180s = false;

    while (__atomic_load_n(&g_stopRequested, __ATOMIC_ACQUIRE) == 0 &&
           __atomic_load_n(&g_il2cppInitDone, __ATOMIC_ACQUIRE) == 0) {
        if (__atomic_load_n(&g_msgPumpIatPatched, __ATOMIC_ACQUIRE) == 0) {
            HMODULE up = GetModuleHandleW(L"UnityPlayer.dll");
            if (up) {
                InstallUnityPlayerMessagePumpIatHooks(up);
            }
        }

        ULONGLONG now = GetTickCount64();
        ULONGLONG elapsedMs = (now >= watchStart) ? (now - watchStart) : 0ULL;
        unsigned long milestoneSec = 0;
        if (!logged15s && elapsedMs >= 15000ULL) {
            logged15s = true;
            milestoneSec = 15;
        } else if (!logged60s && elapsedMs >= 60000ULL) {
            logged60s = true;
            milestoneSec = 60;
        } else if (!logged180s && elapsedMs >= 180000ULL) {
            logged180s = true;
            milestoneSec = 180;
        }

        if (milestoneSec != 0) {
            HMODULE up = GetModuleHandleW(L"UnityPlayer.dll");
            HMODULE ga = GetModuleHandleW(L"GameAssembly.dll");
            void* dom = nullptr;
            if (ga) {
                auto domGet = reinterpret_cast<FnDomainGet>(GetProcAddress(ga, "il2cpp_domain_get"));
                if (domGet) {
                    dom = domGet();
                }
            }
            LogLineFlush(
                "[Watchdog] Waiting for IL2CPP init (%lus elapsed): up=%p ga=%p dom=%p msgPumpPatched=%ld msgPumpHooks=%ld probeTicks=%ld lastAsms=%ld hasForsaken=%ld",
                milestoneSec,
                up,
                ga,
                dom,
                __atomic_load_n(&g_msgPumpIatPatched, __ATOMIC_ACQUIRE),
                __atomic_load_n(&g_msgPumpHookCount, __ATOMIC_ACQUIRE),
                __atomic_load_n(&g_fallbackProbeTicks, __ATOMIC_ACQUIRE),
                __atomic_load_n(&g_fallbackLastAsmCount, __ATOMIC_ACQUIRE),
                __atomic_load_n(&g_fallbackLastHasForsaken, __ATOMIC_ACQUIRE));
        }

        Sleep(250);
    }
    return 0;
}

DWORD WINAPI ReloadJsonWorkerThread(LPVOID) {
    if (__atomic_load_n(&g_stopRequested, __ATOMIC_RELAXED) == 0) {
        if (LoadPatchFromDisk(false)) {
            __atomic_fetch_or(
                &g_pendingRefresh,
                kPendingRefreshSwapSnapshot | kPendingRefreshBindings |
                    kPendingRefreshTmp | kPendingRefreshTmpRelookup,
                __ATOMIC_RELEASE);
        }
    }
    __atomic_store_n(&g_reloadInFlight, 0, __ATOMIC_RELEASE);
    return 0;
}

// ----------------------------------------------------------------------------
// IL2CPP API & Safety Helpers
// ----------------------------------------------------------------------------

// Cold-path only: startup metadata/method pointer inspection.
bool IsReadableAddress(const void* ptr, size_t bytes) {
    uintptr_t addr = reinterpret_cast<uintptr_t>(ptr);
    if (addr < 0x10000ULL || bytes == 0) {
        return false;
    }
    MEMORY_BASIC_INFORMATION mbi{};
    if (VirtualQuery(ptr, &mbi, sizeof(mbi)) != sizeof(mbi)) {
        return false;
    }
    if (mbi.State != MEM_COMMIT) {
        return false;
    }
    if (mbi.Protect & (PAGE_NOACCESS | PAGE_GUARD)) {
        return false;
    }
    constexpr DWORD kReadableMask =
        PAGE_READONLY | PAGE_READWRITE | PAGE_WRITECOPY |
        PAGE_EXECUTE_READ | PAGE_EXECUTE_READWRITE | PAGE_EXECUTE_WRITECOPY;
    if ((mbi.Protect & kReadableMask) == 0) {
        return false;
    }
    uintptr_t regEnd = reinterpret_cast<uintptr_t>(mbi.BaseAddress) + mbi.RegionSize;
    uintptr_t reqEnd = addr + bytes;
    return reqEnd >= addr && reqEnd <= regEnd;
}

// Hot-path pointer sanity check without VirtualQuery kernel syscalls.
inline bool IsLikelyUserPtr(const void* ptr) {
    uintptr_t a = reinterpret_cast<uintptr_t>(ptr);
    return a >= 0x10000ULL && a < 0x0000800000000000ULL;
}

bool IsValidIl2CppString(Il2CppString* s) {
    if (!IsLikelyUserPtr(s) || !g_stringClass || !g_il2cpp.object_get_class) {
        return false;
    }
    return g_il2cpp.object_get_class(reinterpret_cast<Il2CppObject*>(s)) == g_stringClass;
}

bool ResolveIl2CppApi(HMODULE ga) {
    auto getProc = [&](auto& dst, const char* name) -> bool {
        dst = reinterpret_cast<std::remove_reference_t<decltype(dst)>>(GetProcAddress(ga, name));
        if (!dst) {
            LogLineFlush("[IL2CPP] Missing required export: %s", name);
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
    ok &= getProc(g_il2cpp.class_get_parent, "il2cpp_class_get_parent");
    ok &= getProc(g_il2cpp.class_get_methods, "il2cpp_class_get_methods");
    ok &= getProc(g_il2cpp.class_get_fields, "il2cpp_class_get_fields");
    ok &= getProc(g_il2cpp.class_get_field_from_name, "il2cpp_class_get_field_from_name");
    ok &= getProc(g_il2cpp.class_is_valuetype, "il2cpp_class_is_valuetype");
    ok &= getProc(g_il2cpp.class_value_size, "il2cpp_class_value_size");
    ok &= getProc(g_il2cpp.field_get_name, "il2cpp_field_get_name");
    ok &= getProc(g_il2cpp.field_get_offset, "il2cpp_field_get_offset");
    ok &= getProc(g_il2cpp.field_get_flags, "il2cpp_field_get_flags");
    ok &= getProc(g_il2cpp.field_get_type, "il2cpp_field_get_type");
    ok &= getProc(g_il2cpp.field_static_get_value, "il2cpp_field_static_get_value");
    ok &= getProc(g_il2cpp.type_get_type, "il2cpp_type_get_type");
    ok &= getProc(g_il2cpp.method_get_name, "il2cpp_method_get_name");
    ok &= getProc(g_il2cpp.method_get_flags, "il2cpp_method_get_flags");
    ok &= getProc(g_il2cpp.method_get_param_count, "il2cpp_method_get_param_count");
    ok &= getProc(g_il2cpp.method_get_param, "il2cpp_method_get_param");
    ok &= getProc(g_il2cpp.method_get_param_name, "il2cpp_method_get_param_name");
    ok &= getProc(g_il2cpp.string_chars, "il2cpp_string_chars");
    ok &= getProc(g_il2cpp.string_length, "il2cpp_string_length");
    ok &= getProc(g_il2cpp.string_new_utf16, "il2cpp_string_new_utf16");
    ok &= getProc(g_il2cpp.object_get_class, "il2cpp_object_get_class");
    ok &= getProc(g_il2cpp.gchandle_new_weakref, "il2cpp_gchandle_new_weakref");
    ok &= getProc(g_il2cpp.gchandle_get_target, "il2cpp_gchandle_get_target");
    ok &= getProc(g_il2cpp.gchandle_free, "il2cpp_gchandle_free");

    g_il2cpp.class_from_type = reinterpret_cast<FnClassFromType>(GetProcAddress(ga, "il2cpp_class_from_type"));
    if (!g_il2cpp.class_from_type) {
        g_il2cpp.class_from_type = reinterpret_cast<FnClassFromType>(GetProcAddress(ga, "il2cpp_class_from_il2cpp_type"));
    }
    g_il2cpp.method_get_return_type = reinterpret_cast<FnMethodGetReturnType>(GetProcAddress(ga, "il2cpp_method_get_return_type"));
    g_il2cpp.runtime_invoke = reinterpret_cast<FnRuntimeInvoke>(GetProcAddress(ga, "il2cpp_runtime_invoke"));
    g_il2cpp.object_unbox = reinterpret_cast<FnObjectUnbox>(GetProcAddress(ga, "il2cpp_object_unbox"));
    g_il2cpp.gc_is_incremental = reinterpret_cast<FnGcIsIncremental>(GetProcAddress(ga, "il2cpp_gc_is_incremental"));
    g_il2cpp.gchandle_new = reinterpret_cast<FnGcHandleNew>(GetProcAddress(ga, "il2cpp_gchandle_new"));

    uint32_t coffTs = 0;
    if (!GetModulePeRange(ga, g_gaBase, g_gaEnd, &coffTs)) {
        LogLineFlush("[IL2CPP] Invalid GameAssembly.dll PE header");
        return false;
    }

    uint64_t diskSize = 0;
    std::wstring gaPath = GetModulePathDynamic(ga);
    if (!gaPath.empty()) {
        WIN32_FILE_ATTRIBUTE_DATA fad{};
        if (GetFileAttributesExW(ToWin32LongPath(gaPath).c_str(), GetFileExInfoStandard, &fad)) {
            diskSize = (static_cast<uint64_t>(fad.nFileSizeHigh) << 32) | fad.nFileSizeLow;
        }
    }

    LogLine("[IL2CPP] GameAssembly.dll range=0x%llX..0x%llX SizeOfImage=0x%llX FileSize=%llu TimeDateStamp=0x%08X",
            static_cast<unsigned long long>(g_gaBase),
            static_cast<unsigned long long>(g_gaEnd),
            static_cast<unsigned long long>(g_gaEnd - g_gaBase),
            static_cast<unsigned long long>(diskSize),
            static_cast<unsigned>(coffTs));
    return ok;
}

void* GetMethodPointerChecked(const MethodInfo* m) {
    if (!m || !IsReadableAddress(m, sizeof(void*))) {
        return nullptr;
    }
    void* ptr = *reinterpret_cast<void* const*>(m);
    uintptr_t addr = reinterpret_cast<uintptr_t>(ptr);
    if (addr >= g_gaBase && addr < g_gaEnd) {
        return ptr;
    }
    return nullptr;
}

Il2CppObject* GetLocalizationSystemInstance() {
    if (!g_sysGetPtr || !g_sysGetMethod) {
        return nullptr;
    }
    return g_sysGetPtr(g_sysGetMethod);
}

int32_t QueryActiveLanguageNative() {
    if (!g_getActiveLangRawPtr || !g_getActiveLanguageMethod) {
        return -1;
    }
    if (g_getActiveLangIsStatic) {
        auto fn = reinterpret_cast<FnGetActiveLangStatic>(g_getActiveLangRawPtr);
        return fn(g_getActiveLanguageMethod);
    }
    Il2CppObject* sys = GetLocalizationSystemInstance();
    if (!sys) {
        return -1;
    }
    auto fn = reinterpret_cast<FnGetActiveLangInst>(g_getActiveLangRawPtr);
    return fn(sys, g_getActiveLanguageMethod);
}

inline PatchLocale LocaleForLang(int32_t lang) {
    if (g_zhCnLang < 0 && g_zhTwLang < 0) {
        return PatchLocale::ZhCn;
    }
    if (g_zhCnLang >= 0 && lang == g_zhCnLang) {
        return PatchLocale::ZhCn;
    }
    if (g_zhTwLang >= 0 && lang == g_zhTwLang) {
        return PatchLocale::ZhTw;
    }
    return PatchLocale::None;
}

PatchLocale QueryActivePatchLocale() {
    if (g_zhCnLang < 0 && g_zhTwLang < 0) {
        return PatchLocale::ZhCn;
    }
    int32_t langVal = QueryActiveLanguageNative();
    if (langVal < 0) {
        LONG obs = __atomic_load_n(&g_lastObservedLang, __ATOMIC_RELAXED);
        if (obs < 0) {
            return PatchLocale::None;
        }
        return LocaleForLang(static_cast<int32_t>(obs));
    }
    InterlockedCompareExchange(&g_lastObservedLang, langVal, -1);
    return LocaleForLang(langVal);
}

inline PatchLocale GetActivePatchLocaleFast() {
    if (g_zhCnLang < 0 && g_zhTwLang < 0) {
        return PatchLocale::ZhCn;
    }
    LONG obs = __atomic_load_n(&g_lastObservedLang, __ATOMIC_RELAXED);
    if (obs >= 0) {
        return LocaleForLang(static_cast<int32_t>(obs));
    }
    return QueryActivePatchLocale();
}

inline LocaleSnapshot* SelectLocaleSnapshot(PatchSnapshot* snap, PatchLocale loc) {
    if (!snap) {
        return nullptr;
    }
    if (loc == PatchLocale::ZhCn) {
        return &snap->zhCn;
    }
    if (loc == PatchLocale::ZhTw) {
        return &snap->zhTw;
    }
    return nullptr;
}

bool Il2CppStrToU16(Il2CppString* s, std::u16string& out) {
    if (!IsValidIl2CppString(s)) {
        return false;
    }
    const uint16_t* chars = g_il2cpp.string_chars(s);
    int32_t len = g_il2cpp.string_length(s);
    if (!chars || len <= 0) {
        return false;
    }
    out.assign(reinterpret_cast<const char16_t*>(chars), static_cast<size_t>(len));
    return true;
}

bool IsUnityObjectAlive(void* obj) {
    if (!IsLikelyUserPtr(obj) || g_unityObjCachedPtrOffset < 0) {
        return false;
    }
    void* cachedPtr = *reinterpret_cast<void* const*>(reinterpret_cast<const uint8_t*>(obj) + g_unityObjCachedPtrOffset);
    return cachedPtr != nullptr;
}

bool IsTrackedTmpClass(void* obj) {
    if (!IsLikelyUserPtr(obj) || !g_tmpUguiClass) {
        return false;
    }
    Il2CppClass* cls = g_il2cpp.object_get_class(reinterpret_cast<Il2CppObject*>(obj));
    return cls == g_tmpUguiClass;
}

std::u16string GetUnityObjNameSafe(void* obj) {
    std::u16string res;
    if (!g_objGetNamePtr || !IsUnityObjectAlive(obj)) {
        return res;
    }
    Il2CppString* n = g_objGetNamePtr(obj, g_objGetNameMethod);
    Il2CppStrToU16(n, res);
    return res;
}

bool FastRejectUiText(const PatchSnapshot* snap, const uint16_t* chars, int32_t len) {
    if (!snap || !chars || len <= 0 || snap->maxUiLen == 0) {
        return true;
    }
    uint32_t ulen = static_cast<uint32_t>(len);
    if (ulen < snap->minUiLen || ulen > snap->maxUiLen) {
        return true;
    }
    if (ulen < 128u) {
        if ((snap->uiLenMask[ulen >> 6] & (1ULL << (ulen & 63u))) == 0) {
            return true;
        }
    }
    uint16_t c0 = chars[0];
    if (c0 < 0x80u) {
        if ((snap->uiFirstCharMask[c0 >> 6] & (1ULL << (c0 & 63u))) == 0) {
            return true;
        }
    } else if (snap->uiAsciiOnly) {
        return true;
    }
    return false;
}

Il2CppString* ReadTmpTextFieldAssumeAlive(void* obj) {
    if (!IsLikelyUserPtr(obj) || g_tmpTextFieldOffset < 0) {
        return nullptr;
    }
    Il2CppString* s = *reinterpret_cast<Il2CppString* const*>(
        reinterpret_cast<const uint8_t*>(obj) + g_tmpTextFieldOffset);
    return IsValidIl2CppString(s) ? s : nullptr;
}

Il2CppString* ReadTmpTextFieldSafe(void* obj) {
    if (!IsUnityObjectAlive(obj)) {
        return nullptr;
    }
    return ReadTmpTextFieldAssumeAlive(obj);
}

inline uint32_t TrackedTmpPtrHash(const void* p) {
    uint64_t x = reinterpret_cast<uintptr_t>(p);
    x ^= x >> 33;
    x *= 0xff51afd7ed558ccdULL;
    x ^= x >> 33;
    return static_cast<uint32_t>(x & 0xFFu);
}

inline bool MaybeTrackedTmp(const void* p) {
    if (!p || __atomic_load_n(&g_trackedTmpCount, __ATOMIC_ACQUIRE) == 0) {
        return false;
    }
    uint32_t h = TrackedTmpPtrHash(p);
    uint64_t word = __atomic_load_n(&g_trackedTmpBloom[h >> 6], __ATOMIC_ACQUIRE);
    return (word & (1ULL << (h & 63u))) != 0;
}

void RebuildTrackedTmpBloomLocked() {
    uint64_t bits[4] = {0, 0, 0, 0};
    if (g_state) {
        for (const auto& kv : g_state->trackedTmp) {
            uint32_t h = TrackedTmpPtrHash(kv.first);
            bits[h >> 6] |= (1ULL << (h & 63u));
        }
    }
    for (int i = 0; i < 4; ++i) {
        __atomic_store_n(&g_trackedTmpBloom[i], bits[i], __ATOMIC_RELEASE);
    }
}

// ----------------------------------------------------------------------------
// Tracked TMP Weak-Handle Registry (Lock-Free GC Handle Operations)
// ----------------------------------------------------------------------------

void PruneDeadTmpEntriesIfNeeded() {
    if (!g_state || !g_il2cpp.gchandle_get_target || !g_il2cpp.gchandle_free) {
        return;
    }
    struct ProbeItem {
        void* ptr;
        uintptr_t weakHandle;
    };
    std::vector<ProbeItem> probes;
    AcquireSRWLockShared(&g_tmpTrackLock);
    if (g_state->trackedTmp.size() > 512) {
        probes.reserve(g_state->trackedTmp.size());
        for (const auto& kv : g_state->trackedTmp) {
            probes.push_back({kv.first, kv.second.weakHandle});
        }
    }
    ReleaseSRWLockShared(&g_tmpTrackLock);

    if (probes.empty()) {
        return;
    }

    std::vector<ProbeItem> dead;
    for (const auto& p : probes) {
        Il2CppObject* target = p.weakHandle ? g_il2cpp.gchandle_get_target(p.weakHandle) : nullptr;
        if (!target || target != p.ptr || !IsTrackedTmpClass(target) || !IsUnityObjectAlive(target)) {
            dead.push_back(p);
        }
    }
    if (dead.empty()) {
        return;
    }

    std::vector<uintptr_t> handlesToFree;
    handlesToFree.reserve(dead.size());
    AcquireSRWLockExclusive(&g_tmpTrackLock);
    for (const auto& d : dead) {
        auto it = g_state->trackedTmp.find(d.ptr);
        if (it != g_state->trackedTmp.end() && it->second.weakHandle == d.weakHandle) {
            if (it->second.weakHandle) {
                handlesToFree.push_back(it->second.weakHandle);
            }
            g_state->trackedTmp.erase(it);
        }
    }
    RebuildTrackedTmpBloomLocked();
    __atomic_store_n(&g_trackedTmpCount, static_cast<LONG>(g_state->trackedTmp.size()), __ATOMIC_RELEASE);
    ReleaseSRWLockExclusive(&g_tmpTrackLock);

    for (uintptr_t h : handlesToFree) {
        g_il2cpp.gchandle_free(h);
    }
}

void TrackTmpObject(
    void* self,
    std::u16string origText,
    std::u16string objName,
    std::u16string appliedText,
    bool isVersionWatermark = false) {
    if (!g_state || !self || !g_il2cpp.gchandle_new_weakref || !g_il2cpp.gchandle_get_target || !g_il2cpp.gchandle_free) {
        return;
    }
    if (!IsTrackedTmpClass(self) || !IsUnityObjectAlive(self)) {
        return;
    }

    uintptr_t existingHandle = 0;
    AcquireSRWLockShared(&g_tmpTrackLock);
    auto itFound = g_state->trackedTmp.find(self);
    if (itFound != g_state->trackedTmp.end()) {
        existingHandle = itFound->second.weakHandle;
    }
    ReleaseSRWLockShared(&g_tmpTrackLock);

    if (existingHandle != 0) {
        Il2CppObject* target = g_il2cpp.gchandle_get_target(existingHandle);
        if (target == self) {
            AcquireSRWLockExclusive(&g_tmpTrackLock);
            auto it = g_state->trackedTmp.find(self);
            if (it != g_state->trackedTmp.end() && it->second.weakHandle == existingHandle) {
                it->second.origText = std::move(origText);
                it->second.objName = std::move(objName);
                it->second.appliedText = std::move(appliedText);
                it->second.isVersionWatermark = isVersionWatermark;
                ReleaseSRWLockExclusive(&g_tmpTrackLock);
                return;
            }
            ReleaseSRWLockExclusive(&g_tmpTrackLock);
        }
    }

    uintptr_t newHandle = g_il2cpp.gchandle_new_weakref(reinterpret_cast<Il2CppObject*>(self), false);
    if (newHandle == 0) {
        return;
    }

    uintptr_t oldHandleToFree = 0;
    AcquireSRWLockExclusive(&g_tmpTrackLock);
    auto it = g_state->trackedTmp.find(self);
    if (it != g_state->trackedTmp.end()) {
        oldHandleToFree = it->second.weakHandle;
        it->second.weakHandle = newHandle;
        it->second.origText = std::move(origText);
        it->second.objName = std::move(objName);
        it->second.appliedText = std::move(appliedText);
        it->second.isVersionWatermark = isVersionWatermark;
    } else {
        g_state->trackedTmp.emplace(
            self,
            TrackedTmpEntry{
                newHandle,
                std::move(origText),
                std::move(objName),
                std::move(appliedText),
                isVersionWatermark});
    }
    uint32_t h = TrackedTmpPtrHash(self);
    __atomic_fetch_or(&g_trackedTmpBloom[h >> 6], 1ULL << (h & 63u), __ATOMIC_RELEASE);
    __atomic_store_n(&g_trackedTmpCount, static_cast<LONG>(g_state->trackedTmp.size()), __ATOMIC_RELEASE);
    ReleaseSRWLockExclusive(&g_tmpTrackLock);

    if (oldHandleToFree != 0) {
        g_il2cpp.gchandle_free(oldHandleToFree);
    }

    if ((InterlockedIncrement(&g_trackedTmpInsertOps) & 127) == 0) {
        PruneDeadTmpEntriesIfNeeded();
    }
}

void UntrackTmpIfPresent(void* self) {
    if (!g_state || !MaybeTrackedTmp(self)) {
        return;
    }
    bool wasTracked = false;
    AcquireSRWLockShared(&g_tmpTrackLock);
    wasTracked = (g_state->trackedTmp.find(self) != g_state->trackedTmp.end());
    ReleaseSRWLockShared(&g_tmpTrackLock);
    if (!wasTracked) {
        return;
    }

    uintptr_t handleToFree = 0;
    AcquireSRWLockExclusive(&g_tmpTrackLock);
    auto it = g_state->trackedTmp.find(self);
    if (it != g_state->trackedTmp.end()) {
        handleToFree = it->second.weakHandle;
        g_state->trackedTmp.erase(it);
        RebuildTrackedTmpBloomLocked();
        __atomic_store_n(&g_trackedTmpCount, static_cast<LONG>(g_state->trackedTmp.size()), __ATOMIC_RELEASE);
    }
    ReleaseSRWLockExclusive(&g_tmpTrackLock);

    if (handleToFree != 0 && g_il2cpp.gchandle_free) {
        g_il2cpp.gchandle_free(handleToFree);
    }
}

bool HandleNonCandidateTrackedTmp(void* self, std::u16string_view currentText) {
    if (!g_state || !MaybeTrackedTmp(self)) {
        return false;
    }
    uintptr_t handle = 0;
    bool found = false;
    bool appliedMatched = false;

    AcquireSRWLockShared(&g_tmpTrackLock);
    auto it = g_state->trackedTmp.find(self);
    if (it != g_state->trackedTmp.end()) {
        found = true;
        if (!currentText.empty() && it->second.appliedText == currentText) {
            handle = it->second.weakHandle;
            appliedMatched = true;
        }
    }
    ReleaseSRWLockShared(&g_tmpTrackLock);

    if (!found) {
        return false;
    }
    if (appliedMatched && handle != 0 && g_il2cpp.gchandle_get_target &&
        g_il2cpp.gchandle_get_target(handle) == self) {
        return true;
    }

    uintptr_t handleToFree = 0;
    AcquireSRWLockExclusive(&g_tmpTrackLock);
    auto itEx = g_state->trackedTmp.find(self);
    if (itEx != g_state->trackedTmp.end()) {
        handleToFree = itEx->second.weakHandle;
        g_state->trackedTmp.erase(itEx);
        RebuildTrackedTmpBloomLocked();
        __atomic_store_n(&g_trackedTmpCount, static_cast<LONG>(g_state->trackedTmp.size()), __ATOMIC_RELEASE);
    }
    ReleaseSRWLockExclusive(&g_tmpTrackLock);

    if (handleToFree != 0 && g_il2cpp.gchandle_free) {
        g_il2cpp.gchandle_free(handleToFree);
    }
    return false;
}

Il2CppString* GetOrCreateCachedString(PatchSnapshot* snap, const FlatU16Table& table, FlatSlot* slot) {
    if (!slot || slot->valLen == 0) {
        return nullptr;
    }
    Il2CppString* cached = __atomic_load_n(&slot->cached, __ATOMIC_ACQUIRE);
    if (cached) {
        return cached;
    }
    if (slot->valLen > static_cast<uint32_t>(INT32_MAX)) {
        return nullptr;
    }
    Il2CppString* s = g_il2cpp.string_new_utf16(
        reinterpret_cast<const uint16_t*>(table.arena.data() + slot->valOff),
        static_cast<int32_t>(slot->valLen));
    if (!s) {
        return nullptr;
    }
    if (g_il2cpp.gchandle_new) {
        DWORD mainTid = static_cast<DWORD>(__atomic_load_n(&g_mainThreadId, __ATOMIC_RELAXED));
        if (mainTid != 0 && GetCurrentThreadId() == mainTid &&
            __atomic_load_n(&g_activeSnapshot, __ATOMIC_RELAXED) == snap) {
            uintptr_t h = g_il2cpp.gchandle_new(reinterpret_cast<Il2CppObject*>(s), false);
            if (h != 0) {
                snap->cachedGcHandles.push_back(h);
                __atomic_store_n(&slot->cached, s, __ATOMIC_RELEASE);
            }
        }
    }
    return s;
}

FlatSlot* FindNamedUiSlot(LocaleSnapshot* locSnap, std::u16string_view objName, const char16_t* text, size_t textLen) {
    if (!locSnap || objName.empty() || !text || textLen == 0 || locSnap->byUiNamedText.Empty()) {
        return nullptr;
    }
    size_t needed = objName.size() + 1u + textLen;
    if (needed <= 256u) {
        char16_t keyBuf[256];
        memcpy(keyBuf, objName.data(), objName.size() * sizeof(char16_t));
        keyBuf[objName.size()] = u'|';
        memcpy(keyBuf + objName.size() + 1u, text, textLen * sizeof(char16_t));
        return locSnap->byUiNamedText.Find(keyBuf, needed);
    }
    std::u16string key;
    key.reserve(needed);
    key.append(objName);
    key.push_back(u'|');
    key.append(text, textLen);
    return locSnap->byUiNamedText.Find(key.data(), key.size());
}

bool LookupUiInLocale(
    LocaleSnapshot* locSnap,
    std::u16string_view objName,
    const char16_t* text,
    size_t textLen,
    FlatSlot*& outSlot,
    const FlatU16Table*& outTable) {
    outSlot = nullptr;
    outTable = nullptr;
    if (!locSnap || !text || textLen == 0) {
        return false;
    }
    if (!objName.empty()) {
        outSlot = FindNamedUiSlot(locSnap, objName, text, textLen);
        if (outSlot) {
            outTable = &locSnap->byUiNamedText;
            return true;
        }
    }
    if (!locSnap->byUiText.Empty()) {
        outSlot = locSnap->byUiText.Find(text, textLen);
        if (outSlot) {
            outTable = &locSnap->byUiText;
            return true;
        }
    }
    return false;
}

struct DualLocaleUiMatch {
    std::u16string objName;
    FlatSlot* cnSlot = nullptr;
    const FlatU16Table* cnTable = nullptr;
    FlatSlot* twSlot = nullptr;
    const FlatU16Table* twTable = nullptr;
};

bool MatchUiCandidateAnyLocale(
    void* self,
    PatchSnapshot* snap,
    const uint16_t* chars,
    int32_t len,
    DualLocaleUiMatch& out) {
    if (FastRejectUiText(snap, chars, len)) {
        return false;
    }
    const char16_t* u16 = reinterpret_cast<const char16_t*>(chars);
    size_t u16Len = static_cast<size_t>(len);
    bool needsObjName = snap->uiNamedSuffixesUnion.Contains(u16, u16Len);
    FlatSlot* cnDirect = needsObjName ? nullptr : snap->zhCn.byUiText.Find(u16, u16Len);
    FlatSlot* twDirect = needsObjName ? nullptr : snap->zhTw.byUiText.Find(u16, u16Len);
    if (!needsObjName && !cnDirect && !twDirect) {
        return false;
    }
    if (!IsTrackedTmpClass(self) || !IsUnityObjectAlive(self)) {
        return false;
    }
    if (needsObjName) {
        out.objName = GetUnityObjNameSafe(self);
        LookupUiInLocale(&snap->zhCn, out.objName, u16, u16Len, out.cnSlot, out.cnTable);
        LookupUiInLocale(&snap->zhTw, out.objName, u16, u16Len, out.twSlot, out.twTable);
    } else {
        out.cnSlot = cnDirect;
        out.cnTable = cnDirect ? &snap->zhCn.byUiText : nullptr;
        out.twSlot = twDirect;
        out.twTable = twDirect ? &snap->zhTw.byUiText : nullptr;
    }
    return (out.cnSlot != nullptr || out.twSlot != nullptr);
}

bool ContainsAsciiCaseInsensitive(std::u16string_view hay, const char* asciiNeedle) {
    if (!asciiNeedle) {
        return false;
    }
    size_t nlen = strlen(asciiNeedle);
    if (nlen == 0) {
        return true;
    }
    if (hay.size() < nlen) {
        return false;
    }
    auto toLowerAscii = [](char16_t c) -> char16_t {
        return (c >= u'A' && c <= u'Z') ? static_cast<char16_t>(c + (u'a' - u'A')) : c;
    };
    for (size_t i = 0; i <= hay.size() - nlen; ++i) {
        bool match = true;
        for (size_t j = 0; j < nlen; ++j) {
            char16_t nc = static_cast<char16_t>(static_cast<uint8_t>(asciiNeedle[j]));
            if (toLowerAscii(hay[i + j]) != toLowerAscii(nc)) {
                match = false;
                break;
            }
        }
        if (match) {
            return true;
        }
    }
    return false;
}

bool IsPureDigitsOrWhitespace(std::u16string_view sv) {
    bool hasDigit = false;
    for (char16_t c : sv) {
        if (c >= u'0' && c <= u'9') {
            hasDigit = true;
        } else if (c == u' ' || c == u'\t' || c == u'\r' || c == u'\n') {
            continue;
        } else {
            return false;
        }
    }
    return hasDigit;
}

bool IsVersionWatermarkCandidate(
    void* self,
    const uint16_t* chars,
    int32_t len,
    std::u16string& outObjName) {
    outObjName.clear();
    size_t bidLen = __atomic_load_n(&g_detectedBuildIdLen, __ATOMIC_ACQUIRE);
    if (bidLen == 0 || !chars || len <= 0) {
        return false;
    }
    size_t ulen = static_cast<size_t>(len);
    if (ulen < bidLen || ulen > 80u) {
        return false;
    }
    std::u16string_view buildIdView(g_detectedBuildIdU16, bidLen);
    std::u16string_view textView(reinterpret_cast<const char16_t*>(chars), ulen);
    if (textView.find(buildIdView) == std::u16string_view::npos) {
        return false;
    }
    if (textView.find(u"\u6C49\u5316\u4F18\u5316") != std::u16string_view::npos ||
        textView.find(u"\u6F22\u5316\u512A\u5316") != std::u16string_view::npos) {
        return false;
    }
    if (!IsTrackedTmpClass(self) || !IsUnityObjectAlive(self)) {
        return false;
    }
    outObjName = GetUnityObjNameSafe(self);
    if (IsPureDigitsOrWhitespace(textView)) {
        if (!ContainsAsciiCaseInsensitive(outObjName, "version") &&
            !ContainsAsciiCaseInsensitive(outObjName, "build")) {
            return false;
        }
    }
    return true;
}

std::u16string BuildWatermarkText(
    std::u16string_view origText,
    const PatchSnapshot* snap,
    PatchLocale loc,
    bool enabled) {
    if (!enabled || !snap || snap->patchVersionU16.empty() ||
        (loc != PatchLocale::ZhCn && loc != PatchLocale::ZhTw)) {
        return std::u16string(origText);
    }
    std::u16string_view badge = (loc == PatchLocale::ZhTw)
        ? std::u16string_view(u"  |  \u6F22\u5316\u512A\u5316 ")
        : std::u16string_view(u"  |  \u6C49\u5316\u4F18\u5316 ");
    std::u16string out;
    out.reserve(origText.size() + badge.size() + snap->patchVersionU16.size());
    out.append(origText);
    out.append(badge);
    out.append(snap->patchVersionU16);
    return out;
}

void LogWatermarkHit(
    const char* sourceTag,
    PatchLocale loc,
    const uint16_t* origChars,
    int32_t origLen,
    const std::u16string& appliedText) {
    if (__atomic_load_n(&g_watermarkLogCount, __ATOMIC_RELAXED) >= 5) {
        return;
    }
    LONG hits = InterlockedIncrement(&g_watermarkLogCount);
    if (hits <= 5) {
        std::string o8 = Utf16ToUtf8Preview(origChars, origLen, 48);
        std::string a8 = Utf16ToUtf8Preview(
            reinterpret_cast<const uint16_t*>(appliedText.data()),
            static_cast<int32_t>(appliedText.size()),
            64);
        LogLine("[UI-TMP Watermark %s] #%ld (%s) \"%s\" -> \"%s\"",
                sourceTag,
                hits,
                loc == PatchLocale::ZhTw ? "zh_tw" : "zh_cn",
                o8.c_str(),
                a8.c_str());
    }
}

void ApplyTmpTextCached(void* self, Il2CppString* targetStr) {
    if (!targetStr || !g_origTmpSetText || !g_tmpSetTextMethod ||
        !IsTrackedTmpClass(self) || !IsUnityObjectAlive(self)) {
        return;
    }
    LONG tid = static_cast<LONG>(GetCurrentThreadId());
    __atomic_store_n(&g_applyTmpThreadId, tid, __ATOMIC_RELEASE);
    {
        OrigCallScope origScope("ApplyTmpText:orig");
        g_origTmpSetText(self, targetStr, g_tmpSetTextMethod);
    }
    __atomic_store_n(&g_applyTmpThreadId, 0, __ATOMIC_RELEASE);
}

void ApplyTmpTextUtf16(void* self, std::u16string_view targetText) {
    if (!g_origTmpSetText || !g_tmpSetTextMethod ||
        !IsTrackedTmpClass(self) || !IsUnityObjectAlive(self) ||
        targetText.size() > static_cast<size_t>(INT32_MAX)) {
        return;
    }
    Il2CppString* s = g_il2cpp.string_new_utf16(
        reinterpret_cast<const uint16_t*>(targetText.data()),
        static_cast<int32_t>(targetText.size()));
    if (!s) {
        return;
    }
    LONG tid = static_cast<LONG>(GetCurrentThreadId());
    __atomic_store_n(&g_applyTmpThreadId, tid, __ATOMIC_RELEASE);
    {
        OrigCallScope origScope("ApplyTmpText:orig");
        g_origTmpSetText(self, s, g_tmpSetTextMethod);
    }
    __atomic_store_n(&g_applyTmpThreadId, 0, __ATOMIC_RELEASE);
}

void RefreshTrackedTmpTexts(bool reLookup) {
    if (!g_state || !g_domain || !g_origTmpSetText ||
        !g_il2cpp.gchandle_get_target || !g_il2cpp.gchandle_free) {
        return;
    }
    DWORD curTid = GetCurrentThreadId();
    DWORD mainTid = static_cast<DWORD>(__atomic_load_n(&g_mainThreadId, __ATOMIC_ACQUIRE));
    if (mainTid != 0 && curTid != mainTid) {
        LogLine("[Refresh-TMP] WARNING: Ignored off-thread call (tid=%lu main=%lu)",
                static_cast<unsigned long>(curTid), static_cast<unsigned long>(mainTid));
        return;
    }

    LARGE_INTEGER qpcStart{}, qpcEnd{}, qpcFreq{};
    QueryPerformanceCounter(&qpcStart);

    struct SnapshotItem {
        void* ptr;
        uintptr_t weakHandle;
        std::u16string origText;
        std::u16string objName;
        std::u16string appliedText;
        bool isVersionWatermark;
    };
    std::vector<SnapshotItem> items;
    AcquireSRWLockShared(&g_tmpTrackLock);
    items.reserve(g_state->trackedTmp.size());
    for (const auto& kv : g_state->trackedTmp) {
        items.push_back({
            kv.first,
            kv.second.weakHandle,
            kv.second.origText,
            kv.second.objName,
            kv.second.appliedText,
            kv.second.isVersionWatermark});
    }
    ReleaseSRWLockShared(&g_tmpTrackLock);

    PatchSnapshot* snap = __atomic_load_n(&g_activeSnapshot, __ATOMIC_ACQUIRE);
    bool patchEnabled = (__atomic_load_n(&g_enabled, __ATOMIC_RELAXED) != 0);
    PatchLocale loc = patchEnabled ? GetActivePatchLocaleFast() : PatchLocale::None;
    LocaleSnapshot* locSnap = SelectLocaleSnapshot(snap, loc);
    (void)reLookup;

    struct DeadEntry {
        void* ptr;
        uintptr_t weakHandle;
    };
    struct AppliedUpdateEntry {
        void* ptr;
        uintptr_t weakHandle;
        std::u16string newApplied;
    };
    std::vector<DeadEntry> deadItems;
    std::vector<AppliedUpdateEntry> appliedUpdates;
    size_t updated = 0;

    for (const auto& item : items) {
        Il2CppObject* target = item.weakHandle ? g_il2cpp.gchandle_get_target(item.weakHandle) : nullptr;
        if (!target || target != item.ptr || !IsTrackedTmpClass(target) || !IsUnityObjectAlive(target)) {
            deadItems.push_back({item.ptr, item.weakHandle});
            continue;
        }
        std::u16string watermarkDesired;
        std::u16string_view desiredView = item.origText;
        Il2CppString* cachedStr = nullptr;
        if (item.isVersionWatermark) {
            watermarkDesired = BuildWatermarkText(item.origText, snap, loc, patchEnabled);
            desiredView = watermarkDesired;
            std::u16string newApplied = (desiredView != item.origText)
                ? watermarkDesired
                : std::u16string();
            if (newApplied != item.appliedText) {
                appliedUpdates.push_back({item.ptr, item.weakHandle, std::move(newApplied)});
            }
        } else {
            FlatSlot* slot = nullptr;
            const FlatU16Table* hitTable = nullptr;
            if (locSnap && LookupUiInLocale(locSnap, item.objName, item.origText.data(), item.origText.size(), slot, hitTable)) {
                desiredView = hitTable->ValView(*slot);
                if (desiredView != item.appliedText) {
                    appliedUpdates.push_back({item.ptr, item.weakHandle, std::u16string(desiredView)});
                }
                cachedStr = GetOrCreateCachedString(snap, *hitTable, slot);
            } else {
                if (!item.appliedText.empty()) {
                    appliedUpdates.push_back({item.ptr, item.weakHandle, std::u16string()});
                }
            }
        }
        Il2CppString* curStr = ReadTmpTextFieldAssumeAlive(target);
        bool matches = false;
        if (curStr) {
            const uint16_t* curChars = g_il2cpp.string_chars(curStr);
            int32_t curLen = g_il2cpp.string_length(curStr);
            if (curChars && curLen > 0) {
                std::u16string_view curView(
                    reinterpret_cast<const char16_t*>(curChars),
                    static_cast<size_t>(curLen));
                matches = (curView == desiredView);
            }
        }
        if (!matches) {
            if (cachedStr) {
                ApplyTmpTextCached(target, cachedStr);
            } else {
                ApplyTmpTextUtf16(target, desiredView);
            }
            ++updated;
        }
    }

    if (!deadItems.empty() || !appliedUpdates.empty()) {
        std::vector<uintptr_t> handlesToFree;
        handlesToFree.reserve(deadItems.size());
        AcquireSRWLockExclusive(&g_tmpTrackLock);
        for (auto& u : appliedUpdates) {
            auto it = g_state->trackedTmp.find(u.ptr);
            if (it != g_state->trackedTmp.end() && it->second.weakHandle == u.weakHandle) {
                it->second.appliedText = std::move(u.newApplied);
            }
        }
        for (const auto& d : deadItems) {
            auto it = g_state->trackedTmp.find(d.ptr);
            if (it != g_state->trackedTmp.end() && it->second.weakHandle == d.weakHandle) {
                if (it->second.weakHandle) {
                    handlesToFree.push_back(it->second.weakHandle);
                }
                g_state->trackedTmp.erase(it);
            }
        }
        if (!deadItems.empty()) {
            RebuildTrackedTmpBloomLocked();
            __atomic_store_n(&g_trackedTmpCount, static_cast<LONG>(g_state->trackedTmp.size()), __ATOMIC_RELEASE);
        }
        ReleaseSRWLockExclusive(&g_tmpTrackLock);

        for (uintptr_t h : handlesToFree) {
            g_il2cpp.gchandle_free(h);
        }
    }

    QueryPerformanceCounter(&qpcEnd);
    QueryPerformanceFrequency(&qpcFreq);
    double ms = qpcFreq.QuadPart > 0
        ? (static_cast<double>(qpcEnd.QuadPart - qpcStart.QuadPart) * 1000.0 / static_cast<double>(qpcFreq.QuadPart))
        : 0.0;
    LogLine("[Refresh-TMP] tracked=%zu updated=%zu pruned=%zu loc=%u (%.2fms)",
            items.size(), updated, deadItems.size(), static_cast<unsigned>(loc), ms);
}

// ----------------------------------------------------------------------------
// Localization Lookup & Hooks
// ----------------------------------------------------------------------------

Il2CppString* TryTranslateById(Il2CppString* idStr, PatchLocale loc, const char* sourceTag) {
    if (!g_state || !idStr || loc == PatchLocale::None ||
        __atomic_load_n(&g_stopRequested, __ATOMIC_RELAXED) != 0 ||
        __atomic_load_n(&g_enabled, __ATOMIC_RELAXED) == 0) {
        return nullptr;
    }
    PatchSnapshot* snap = __atomic_load_n(&g_activeSnapshot, __ATOMIC_ACQUIRE);
    LocaleSnapshot* locSnap = SelectLocaleSnapshot(snap, loc);
    if (!locSnap || locSnap->byId.Empty()) {
        return nullptr;
    }
    const uint16_t* chars = g_il2cpp.string_chars(idStr);
    int32_t len = g_il2cpp.string_length(idStr);
    if (!chars || len <= 0) {
        return nullptr;
    }

    FlatSlot* slot = locSnap->byId.Find(
        reinterpret_cast<const char16_t*>(chars),
        static_cast<size_t>(len));
    if (slot) {
        Il2CppString* result = GetOrCreateCachedString(snap, locSnap->byId, slot);
        if (result && __atomic_load_n(&g_hitLogCount, __ATOMIC_RELAXED) < 10) {
            LONG hitNum = InterlockedIncrement(&g_hitLogCount);
            if (hitNum <= 10) {
                std::string keyUtf8 = Utf16ToUtf8Preview(chars, len, 64);
                std::string valUtf8 = Utf16ToUtf8Preview(
                    reinterpret_cast<const uint16_t*>(locSnap->byId.arena.data() + slot->valOff),
                    static_cast<int32_t>(slot->valLen),
                    48);
                LogLine("[Hook %s] HIT #%ld (%s) id=\"%s\" -> \"%s\"",
                        sourceTag, hitNum, loc == PatchLocale::ZhTw ? "zh_tw" : "zh_cn",
                        keyUtf8.c_str(), valUtf8.c_str());
            }
        }
        return result;
    }

    if (__atomic_load_n(&g_missLogCount, __ATOMIC_RELAXED) < 5) {
        LONG misses = InterlockedIncrement(&g_missLogCount);
        if (misses <= 5) {
            std::string missUtf8 = Utf16ToUtf8Preview(chars, len, 64);
            LogLine("[Hook %s] MISS #%ld (%s) id=\"%s\"",
                    sourceTag, misses, loc == PatchLocale::ZhTw ? "zh_tw" : "zh_cn",
                    missUtf8.c_str());
        }
    }
    return nullptr;
}

bool HasPatchByIdForLocale(Il2CppString* idStr, PatchLocale loc) {
    if (!g_state || !idStr || loc == PatchLocale::None ||
        __atomic_load_n(&g_stopRequested, __ATOMIC_RELAXED) != 0 ||
        __atomic_load_n(&g_enabled, __ATOMIC_RELAXED) == 0) {
        return false;
    }
    PatchSnapshot* snap = __atomic_load_n(&g_activeSnapshot, __ATOMIC_ACQUIRE);
    LocaleSnapshot* locSnap = SelectLocaleSnapshot(snap, loc);
    if (!locSnap || locSnap->byId.Empty()) {
        return false;
    }
    const uint16_t* chars = g_il2cpp.string_chars(idStr);
    int32_t len = g_il2cpp.string_length(idStr);
    if (!chars || len <= 0) {
        return false;
    }
    return locSnap->byId.Contains(
        reinterpret_cast<const char16_t*>(chars),
        static_cast<size_t>(len));
}

bool HasPatchByIdAnyLocale(Il2CppString* idStr) {
    if (!g_state || !idStr ||
        __atomic_load_n(&g_stopRequested, __ATOMIC_RELAXED) != 0 ||
        __atomic_load_n(&g_enabled, __ATOMIC_RELAXED) == 0) {
        return false;
    }
    PatchSnapshot* snap = __atomic_load_n(&g_activeSnapshot, __ATOMIC_ACQUIRE);
    if (!snap) {
        return false;
    }
    const uint16_t* chars = g_il2cpp.string_chars(idStr);
    int32_t len = g_il2cpp.string_length(idStr);
    if (!chars || len <= 0) {
        return false;
    }
    const char16_t* u16 = reinterpret_cast<const char16_t*>(chars);
    size_t u16Len = static_cast<size_t>(len);
    return snap->zhCn.byId.Contains(u16, u16Len) ||
           snap->zhTw.byId.Contains(u16, u16Len);
}

Il2CppString* TryTranslateTextAsset(void* asset, PatchLocale loc, const char* sourceTag) {
    if (!g_state || loc == PatchLocale::None ||
        __atomic_load_n(&g_stopRequested, __ATOMIC_RELAXED) != 0 ||
        __atomic_load_n(&g_enabled, __ATOMIC_RELAXED) == 0 ||
        !IsUnityObjectAlive(asset)) {
        return nullptr;
    }
    PatchSnapshot* snap = __atomic_load_n(&g_activeSnapshot, __ATOMIC_ACQUIRE);
    LocaleSnapshot* locSnap = SelectLocaleSnapshot(snap, loc);
    if (!locSnap || locSnap->textAssets.Empty()) {
        return nullptr;
    }
    std::u16string assetName = GetUnityObjNameSafe(asset);
    if (assetName.empty()) {
        return nullptr;
    }

    FlatSlot* slot = locSnap->textAssets.Find(assetName.data(), assetName.size());
    if (!slot) {
        return nullptr;
    }
    Il2CppString* res = GetOrCreateCachedString(snap, locSnap->textAssets, slot);
    if (res && __atomic_load_n(&g_hitLogCount, __ATOMIC_RELAXED) < 10) {
        LONG hitNum = InterlockedIncrement(&g_hitLogCount);
        if (hitNum <= 10) {
            std::string nameUtf8 = Utf16ToUtf8Preview(
                reinterpret_cast<const uint16_t*>(assetName.data()),
                static_cast<int32_t>(assetName.size()),
                48);
            LogLine("[Hook %s] HIT #%ld (%s) asset=\"%s\" len=%u",
                    sourceTag, hitNum, loc == PatchLocale::ZhTw ? "zh_tw" : "zh_cn",
                    nameUtf8.c_str(), slot->valLen);
        }
    }
    return res;
}

Il2CppString* ReadLocalizedMessageId(void* objOrStruct, bool fromInstanceMethod) {
    if (!IsLikelyUserPtr(objOrStruct) || g_msgIdOffsetBoxed < 0) {
        return nullptr;
    }
    int32_t offset = -1;
    if (fromInstanceMethod) {
        offset = g_msgIsValueType ? g_msgIdOffsetUnboxed : g_msgIdOffsetBoxed;
    } else if (!g_msgIsValueType) {
        offset = g_msgIdOffsetBoxed;
    } else {
        bool passedInReg = (g_msgValueSize == 1 || g_msgValueSize == 2 ||
                            g_msgValueSize == 4 || g_msgValueSize == 8);
        if (passedInReg) {
            if (g_msgValueSize == static_cast<int32_t>(sizeof(void*)) && g_msgIdOffsetUnboxed == 0) {
                Il2CppString* direct = reinterpret_cast<Il2CppString*>(objOrStruct);
                return IsValidIl2CppString(direct) ? direct : nullptr;
            }
            return nullptr;
        }
        offset = g_msgIdOffsetUnboxed;
    }
    if (offset < 0) {
        return nullptr;
    }
    const void* fieldAddr = reinterpret_cast<const uint8_t*>(objOrStruct) + offset;
    Il2CppString* candidate = *reinterpret_cast<Il2CppString* const*>(fieldAddr);
    return IsValidIl2CppString(candidate) ? candidate : nullptr;
}

struct HiddenMsgFieldGuard {
    CRITICAL_SECTION* cs = nullptr;
    uint8_t* hiddenPtr = nullptr;
    uint8_t savedHidden = 0;
    Il2CppString** enPtr = nullptr;
    Il2CppString* savedEn = nullptr;
    bool restoreEn = false;
    bool active = false;

    HiddenMsgFieldGuard(
        CRITICAL_SECTION* lock,
        void* msgObj,
        int32_t hiddenOffset,
        int32_t enOffset = -1,
        Il2CppString* tempEnIfEmpty = nullptr) noexcept
        : cs(lock) {
        if (!cs || !msgObj || hiddenOffset < 0) {
            return;
        }
        EnterCriticalSection(cs);
        active = true;
        uint8_t* base = reinterpret_cast<uint8_t*>(msgObj);
        hiddenPtr = base + hiddenOffset;
        savedHidden = *hiddenPtr;
        *hiddenPtr = 0;

        if (enOffset >= 0 && tempEnIfEmpty) {
            enPtr = reinterpret_cast<Il2CppString**>(base + enOffset);
            savedEn = *enPtr;
            if (!IsValidIl2CppString(savedEn) || g_il2cpp.string_length(savedEn) <= 0) {
                restoreEn = true;
                *enPtr = tempEnIfEmpty;
            }
        }
    }

    ~HiddenMsgFieldGuard() {
        if (!active) {
            return;
        }
        if (restoreEn && enPtr) {
            *enPtr = savedEn;
        }
        if (hiddenPtr) {
            *hiddenPtr = savedHidden;
        }
        LeaveCriticalSection(cs);
    }

    HiddenMsgFieldGuard(const HiddenMsgFieldGuard&) = delete;
    HiddenMsgFieldGuard& operator=(const HiddenMsgFieldGuard&) = delete;
};

Il2CppString* Hook_MsgGetRawText0(void* self, const MethodInfo* method) {
    ActiveHookScope hookScope("MsgGetRawText0");
    if (__atomic_load_n(&g_stopRequested, __ATOMIC_RELAXED) == 0 &&
        __atomic_load_n(&g_enabled, __ATOMIC_RELAXED) != 0) {
        PatchLocale loc = GetActivePatchLocaleFast();
        if (loc != PatchLocale::None) {
            Il2CppString* patched = TryTranslateById(
                ReadLocalizedMessageId(self, true), loc, "LocalizedMessage::GetRawText()");
            if (patched) {
                return patched;
            }
        }
    }
    OrigCallScope origScope("MsgGetRawText0:orig");
    return g_origMsgGetRawText0(self, method);
}

Il2CppString* Hook_MsgGetRawText1(void* self, int32_t lang, const MethodInfo* method) {
    ActiveHookScope hookScope("MsgGetRawText1");
    if (__atomic_load_n(&g_stopRequested, __ATOMIC_RELAXED) == 0 &&
        __atomic_load_n(&g_enabled, __ATOMIC_RELAXED) != 0) {
        PatchLocale loc = LocaleForLang(lang);
        if (loc != PatchLocale::None) {
            Il2CppString* patched = TryTranslateById(
                ReadLocalizedMessageId(self, true), loc, "LocalizedMessage::GetRawText(lang)");
            if (patched) {
                return patched;
            }
        }
    }
    OrigCallScope origScope("MsgGetRawText1:orig");
    return g_origMsgGetRawText1(self, lang, method);
}

Il2CppString* Hook_MsgGetRawTextStatic1(void* msg, const MethodInfo* method) {
    ActiveHookScope hookScope("MsgGetRawTextStatic1");
    if (__atomic_load_n(&g_stopRequested, __ATOMIC_RELAXED) == 0 &&
        __atomic_load_n(&g_enabled, __ATOMIC_RELAXED) != 0) {
        PatchLocale loc = GetActivePatchLocaleFast();
        if (loc != PatchLocale::None) {
            Il2CppString* patched = TryTranslateById(
                ReadLocalizedMessageId(msg, false), loc, "LocalizedMessage::GetRawText(msg)");
            if (patched) {
                return patched;
            }
        }
    }
    OrigCallScope origScope("MsgGetRawTextStatic1:orig");
    return g_origMsgGetRawTextStatic1(msg, method);
}

Il2CppString* Hook_SysGetRawForCurrStatic(void* msg, const MethodInfo* method) {
    ActiveHookScope hookScope("SysGetRawForCurrStatic");
    if (__atomic_load_n(&g_stopRequested, __ATOMIC_RELAXED) == 0 &&
        __atomic_load_n(&g_enabled, __ATOMIC_RELAXED) != 0) {
        PatchLocale loc = GetActivePatchLocaleFast();
        if (loc != PatchLocale::None) {
            Il2CppString* patched = TryTranslateById(
                ReadLocalizedMessageId(msg, false),
                loc,
                "LocalizationSystem::GetRawTextForCurrentLanguage(1)");
            if (patched) {
                return patched;
            }
        }
    }
    OrigCallScope origScope("SysGetRawForCurrStatic:orig");
    return g_origSysGetRawForCurrStatic(msg, method);
}

Il2CppString* Hook_SysGetRawForCurrStatic2(void* msg, int32_t lang, const MethodInfo* method) {
    ActiveHookScope hookScope("SysGetRawForCurrStatic2");
    if (__atomic_load_n(&g_stopRequested, __ATOMIC_RELAXED) == 0 &&
        __atomic_load_n(&g_enabled, __ATOMIC_RELAXED) != 0) {
        PatchLocale loc = LocaleForLang(lang);
        if (loc != PatchLocale::None) {
            Il2CppString* patched = TryTranslateById(
                ReadLocalizedMessageId(msg, false),
                loc,
                "LocalizationSystem::GetRawTextForCurrentLanguage(msg,lang)");
            if (patched) {
                return patched;
            }
        }
    }
    OrigCallScope origScope("SysGetRawForCurrStatic2:orig");
    return g_origSysGetRawForCurrStatic2(msg, lang, method);
}

Il2CppString* Hook_SysGetRawForCurrInst(void* self, void* msg, const MethodInfo* method) {
    ActiveHookScope hookScope("SysGetRawForCurrInst");
    if (__atomic_load_n(&g_stopRequested, __ATOMIC_RELAXED) == 0 &&
        __atomic_load_n(&g_enabled, __ATOMIC_RELAXED) != 0) {
        PatchLocale loc = GetActivePatchLocaleFast();
        if (loc != PatchLocale::None) {
            Il2CppString* patched = TryTranslateById(
                ReadLocalizedMessageId(msg, false),
                loc,
                "LocalizationSystem::GetRawTextForCurrentLanguage(inst)");
            if (patched) {
                return patched;
            }
        }
    }
    OrigCallScope origScope("SysGetRawForCurrInst:orig");
    return g_origSysGetRawForCurrInst(self, msg, method);
}

uint64_t Hook_SysFromLocalizedMessage(void* self, void* msg, const MethodInfo* method) {
    ActiveHookScope hookScope("SysFromLocalizedMessage");
    if (__atomic_load_n(&g_stopRequested, __ATOMIC_RELAXED) != 0 ||
        __atomic_load_n(&g_enabled, __ATOMIC_RELAXED) == 0 ||
        !g_state || !g_state->hiddenMsgPatchCsInit ||
        !IsLikelyUserPtr(msg) || g_msgIsValueType ||
        g_msgHiddenOffsetBoxed < 0 || g_msgEnglishOffsetBoxed < 0) {
        OrigCallScope origScope("SysFromLocalizedMessage:orig");
        return g_origSysFromLocalizedMessage(self, msg, method);
    }

    const uint8_t* msgBytes = reinterpret_cast<const uint8_t*>(msg);
    uint8_t hidden = *reinterpret_cast<const uint8_t*>(msgBytes + g_msgHiddenOffsetBoxed);
    Il2CppString* enStr = *reinterpret_cast<Il2CppString* const*>(msgBytes + g_msgEnglishOffsetBoxed);
    bool enEmpty = (!IsValidIl2CppString(enStr) || g_il2cpp.string_length(enStr) <= 0);
    if (hidden == 0 && !enEmpty) {
        OrigCallScope origScope("SysFromLocalizedMessage:orig");
        return g_origSysFromLocalizedMessage(self, msg, method);
    }

    Il2CppString* idStr = ReadLocalizedMessageId(msg, false);
    if (!idStr || !HasPatchByIdAnyLocale(idStr)) {
        OrigCallScope origScope("SysFromLocalizedMessage:orig");
        return g_origSysFromLocalizedMessage(self, msg, method);
    }

    uint64_t ret = 0;
    uint8_t savedHidden = 0;
    bool needTempEn = false;
    {
        HiddenMsgFieldGuard guard(
            &g_state->hiddenMsgPatchCs,
            msg,
            g_msgHiddenOffsetBoxed,
            g_msgEnglishOffsetBoxed,
            idStr);
        savedHidden = guard.savedHidden;
        needTempEn = guard.restoreEn;
        OrigCallScope origScope("SysFromLocalizedMessage:orig");
        ret = g_origSysFromLocalizedMessage(self, msg, method);
    }

    if (__atomic_load_n(&g_hiddenBypassLogCount, __ATOMIC_RELAXED) < 10) {
        LONG hitNum = InterlockedIncrement(&g_hiddenBypassLogCount);
        if (hitNum <= 10) {
            const uint16_t* chars = g_il2cpp.string_chars(idStr);
            int32_t len = g_il2cpp.string_length(idStr);
            std::string idUtf8 = Utf16ToUtf8Preview(chars, len, 64);
            LogLine("[Hook HiddenBypass] FromLocalizedMessage #%ld id=\"%s\" (savedHidden=%u needTempEn=%d)",
                    hitNum, idUtf8.c_str(), static_cast<unsigned>(savedHidden), needTempEn ? 1 : 0);
        }
    }
    return ret;
}

uint64_t Hook_SysNodeToCommandsTranslation(void* self, void* msg, void* cmds, void* ctx, const MethodInfo* method) {
    ActiveHookScope hookScope("SysNodeToCommandsTranslation");
    if (__atomic_load_n(&g_stopRequested, __ATOMIC_RELAXED) != 0 ||
        __atomic_load_n(&g_enabled, __ATOMIC_RELAXED) == 0 ||
        !g_state || !g_state->hiddenMsgPatchCsInit ||
        !IsLikelyUserPtr(msg) || g_msgIsValueType ||
        g_msgHiddenOffsetBoxed < 0) {
        OrigCallScope origScope("SysNodeToCommandsTranslation:orig");
        return g_origSysNodeToCommandsTranslation(self, msg, cmds, ctx, method);
    }

    uint8_t* hiddenPtr = reinterpret_cast<uint8_t*>(msg) + g_msgHiddenOffsetBoxed;
    if (*hiddenPtr == 0) {
        OrigCallScope origScope("SysNodeToCommandsTranslation:orig");
        return g_origSysNodeToCommandsTranslation(self, msg, cmds, ctx, method);
    }

    PatchLocale loc = GetActivePatchLocaleFast();
    Il2CppString* idStr = ReadLocalizedMessageId(msg, false);
    if (loc != PatchLocale::None && idStr && HasPatchByIdForLocale(idStr, loc)) {
        uint64_t ret = 0;
        {
            HiddenMsgFieldGuard guard(&g_state->hiddenMsgPatchCs, msg, g_msgHiddenOffsetBoxed);
            OrigCallScope origScope("SysNodeToCommandsTranslation:orig");
            ret = g_origSysNodeToCommandsTranslation(self, msg, cmds, ctx, method);
        }
        return ret;
    }

    OrigCallScope origScope("SysNodeToCommandsTranslation:orig");
    return g_origSysNodeToCommandsTranslation(self, msg, cmds, ctx, method);
}

Il2CppString* Hook_MsgResolveText3(void* self, int32_t lang, int32_t gender, Il2CppString* defaultMsg, const MethodInfo* method) {
    ActiveHookScope hookScope("MsgResolveText3");
    if (__atomic_load_n(&g_stopRequested, __ATOMIC_RELAXED) != 0 ||
        __atomic_load_n(&g_enabled, __ATOMIC_RELAXED) == 0 ||
        !g_state || !g_state->hiddenMsgPatchCsInit ||
        !IsLikelyUserPtr(self) || g_msgIsValueType ||
        g_msgHiddenOffsetBoxed < 0) {
        OrigCallScope origScope("MsgResolveText3:orig");
        return g_origMsgResolveText3(self, lang, gender, defaultMsg, method);
    }

    uint8_t* hiddenPtr = reinterpret_cast<uint8_t*>(self) + g_msgHiddenOffsetBoxed;
    if (*hiddenPtr == 0) {
        OrigCallScope origScope("MsgResolveText3:orig");
        return g_origMsgResolveText3(self, lang, gender, defaultMsg, method);
    }

    PatchLocale loc = LocaleForLang(lang);
    Il2CppString* idStr = ReadLocalizedMessageId(self, true);
    if (loc != PatchLocale::None && idStr && HasPatchByIdForLocale(idStr, loc)) {
        HiddenMsgFieldGuard guard(&g_state->hiddenMsgPatchCs, self, g_msgHiddenOffsetBoxed);
        OrigCallScope origScope("MsgResolveText3:orig");
        return g_origMsgResolveText3(self, lang, gender, defaultMsg, method);
    }

    OrigCallScope origScope("MsgResolveText3:orig");
    return g_origMsgResolveText3(self, lang, gender, defaultMsg, method);
}

Il2CppString* Hook_TextAssetGetText0(void* self, const MethodInfo* method) {
    ActiveHookScope hookScope("TextAssetGetText0");
    if (__atomic_load_n(&g_stopRequested, __ATOMIC_RELAXED) == 0 &&
        __atomic_load_n(&g_enabled, __ATOMIC_RELAXED) != 0) {
        PatchLocale loc = GetActivePatchLocaleFast();
        if (loc != PatchLocale::None) {
            Il2CppString* patched = TryTranslateTextAsset(self, loc, "LocalizedTextAsset::GetText()");
            if (patched) {
                return patched;
            }
        }
    }
    OrigCallScope origScope("TextAssetGetText0:orig");
    return g_origTextAssetGetText0(self, method);
}

Il2CppString* Hook_TextAssetGetText2(void* self, int32_t lang, Il2CppString* fallbackText, const MethodInfo* method) {
    ActiveHookScope hookScope("TextAssetGetText2");
    if (__atomic_load_n(&g_stopRequested, __ATOMIC_RELAXED) == 0 &&
        __atomic_load_n(&g_enabled, __ATOMIC_RELAXED) != 0) {
        PatchLocale loc = LocaleForLang(lang);
        if (loc != PatchLocale::None) {
            Il2CppString* patched = TryTranslateTextAsset(self, loc, "LocalizedTextAsset::GetText(lang,str)");
            if (patched) {
                return patched;
            }
        }
    }
    OrigCallScope origScope("TextAssetGetText2:orig");
    return g_origTextAssetGetText2(self, lang, fallbackText, method);
}

void Hook_SysSetActiveLang(void* self, int32_t value, const MethodInfo* method) {
    ActiveHookScope hookScope("SysSetActiveLang");
    LONG prev = InterlockedExchange(&g_lastObservedLang, value);
    {
        OrigCallScope origScope("SysSetActiveLang:orig");
        g_origSysSetActiveLang(self, value, method);
    }
    if (prev == value || __atomic_load_n(&g_stopRequested, __ATOMIC_RELAXED) != 0) {
        return;
    }
    LogLine("[Lang] ActiveLanguage changed: %ld -> %d", prev, value);
    DWORD mainTid = static_cast<DWORD>(__atomic_load_n(&g_mainThreadId, __ATOMIC_ACQUIRE));
    if (mainTid != 0 && GetCurrentThreadId() == mainTid) {
        RefreshTrackedTmpTexts(true);
    } else {
        __atomic_fetch_or(&g_pendingRefresh, kPendingRefreshTmp | kPendingRefreshTmpRelookup, __ATOMIC_RELEASE);
    }
}

void Hook_TmpOnEnable(void* self, const MethodInfo* method) {
    ActiveHookScope hookScope("TmpOnEnable");
    {
        OrigCallScope origScope("TmpOnEnable:orig");
        g_origTmpOnEnable(self, method);
    }
    if (__atomic_load_n(&g_stopRequested, __ATOMIC_RELAXED) != 0) {
        return;
    }
    PatchSnapshot* snap = __atomic_load_n(&g_activeSnapshot, __ATOMIC_ACQUIRE);
    if (!snap) {
        return;
    }

    Il2CppString* rawText = ReadTmpTextFieldAssumeAlive(self);
    if (!rawText) {
        return;
    }
    const uint16_t* chars = g_il2cpp.string_chars(rawText);
    int32_t len = g_il2cpp.string_length(rawText);
    DualLocaleUiMatch match;
    if (MatchUiCandidateAnyLocale(self, snap, chars, len, match)) {
        PatchLocale loc = (__atomic_load_n(&g_enabled, __ATOMIC_RELAXED) != 0)
            ? GetActivePatchLocaleFast()
            : PatchLocale::None;
        FlatSlot* activeSlot = (loc == PatchLocale::ZhCn) ? match.cnSlot
                             : (loc == PatchLocale::ZhTw) ? match.twSlot
                                                          : nullptr;
        const FlatU16Table* activeTable = (loc == PatchLocale::ZhCn) ? match.cnTable
                                        : (loc == PatchLocale::ZhTw) ? match.twTable
                                                                     : nullptr;

        std::u16string origCopy(reinterpret_cast<const char16_t*>(chars), static_cast<size_t>(len));
        std::u16string appliedCopy;
        std::u16string_view trView;
        if (activeSlot && activeTable) {
            trView = activeTable->ValView(*activeSlot);
            appliedCopy.assign(trView);
        }
        TrackTmpObject(self, std::move(origCopy), match.objName, std::move(appliedCopy), false);

        if (activeSlot && activeTable) {
            if (__atomic_load_n(&g_tmpHitLogCount, __ATOMIC_RELAXED) < 20) {
                LONG hits = InterlockedIncrement(&g_tmpHitLogCount);
                if (hits <= 20) {
                    std::string n8 = Utf16ToUtf8Preview(
                        reinterpret_cast<const uint16_t*>(match.objName.data()),
                        static_cast<int32_t>(match.objName.size()), 32);
                    std::string o8 = Utf16ToUtf8Preview(chars, len, 48);
                    std::string z8 = Utf16ToUtf8Preview(
                        reinterpret_cast<const uint16_t*>(trView.data()),
                        static_cast<int32_t>(trView.size()), 48);
                    LogLine("[UI-TMP OnEnable] HIT #%ld (%s) go=\"%s\" \"%s\" -> \"%s\"",
                            hits, loc == PatchLocale::ZhTw ? "zh_tw" : "zh_cn",
                            n8.c_str(), o8.c_str(), z8.c_str());
                }
            }
            Il2CppString* cachedStr = GetOrCreateCachedString(snap, *activeTable, activeSlot);
            if (cachedStr) {
                ApplyTmpTextCached(self, cachedStr);
            }
        }
        return;
    }

    std::u16string wmObjName;
    if (IsVersionWatermarkCandidate(self, chars, len, wmObjName)) {
        bool patchEnabled = (__atomic_load_n(&g_enabled, __ATOMIC_RELAXED) != 0);
        PatchLocale loc = patchEnabled ? GetActivePatchLocaleFast() : PatchLocale::None;
        std::u16string origCopy(reinterpret_cast<const char16_t*>(chars), static_cast<size_t>(len));
        std::u16string watermarkText = BuildWatermarkText(origCopy, snap, loc, patchEnabled);
        bool hasWatermark = (watermarkText != origCopy);
        std::u16string appliedCopy = hasWatermark ? watermarkText : std::u16string();
        TrackTmpObject(self, std::move(origCopy), std::move(wmObjName), appliedCopy, true);
        if (hasWatermark) {
            LogWatermarkHit("OnEnable", loc, chars, len, appliedCopy);
            ApplyTmpTextUtf16(self, appliedCopy);
        }
    }
}

void Hook_TmpSetText(void* self, Il2CppString* value, const MethodInfo* method) {
    ActiveHookScope hookScope("TmpSetText");
    if (__atomic_load_n(&g_stopRequested, __ATOMIC_RELAXED) != 0) {
        OrigCallScope origScope("TmpSetText:orig");
        g_origTmpSetText(self, value, method);
        return;
    }
    LONG applyTid = __atomic_load_n(&g_applyTmpThreadId, __ATOMIC_ACQUIRE);
    if (applyTid != 0 && applyTid == static_cast<LONG>(GetCurrentThreadId())) {
        OrigCallScope origScope("TmpSetText:orig");
        g_origTmpSetText(self, value, method);
        return;
    }

    PatchSnapshot* snap = __atomic_load_n(&g_activeSnapshot, __ATOMIC_ACQUIRE);
    std::u16string_view curView;
    if (snap && IsValidIl2CppString(value)) {
        const uint16_t* chars = g_il2cpp.string_chars(value);
        int32_t len = g_il2cpp.string_length(value);
        if (chars && len > 0) {
            curView = std::u16string_view(reinterpret_cast<const char16_t*>(chars), static_cast<size_t>(len));
            DualLocaleUiMatch match;
            if (MatchUiCandidateAnyLocale(self, snap, chars, len, match)) {
                PatchLocale loc = (__atomic_load_n(&g_enabled, __ATOMIC_RELAXED) != 0)
                    ? GetActivePatchLocaleFast()
                    : PatchLocale::None;
                FlatSlot* activeSlot = (loc == PatchLocale::ZhCn) ? match.cnSlot
                                     : (loc == PatchLocale::ZhTw) ? match.twSlot
                                                                  : nullptr;
                const FlatU16Table* activeTable = (loc == PatchLocale::ZhCn) ? match.cnTable
                                                : (loc == PatchLocale::ZhTw) ? match.twTable
                                                                             : nullptr;

                std::u16string origCopy(curView);
                std::u16string appliedCopy;
                std::u16string_view trView;
                if (activeSlot && activeTable) {
                    trView = activeTable->ValView(*activeSlot);
                    appliedCopy.assign(trView);
                }
                TrackTmpObject(self, std::move(origCopy), match.objName, std::move(appliedCopy), false);

                if (activeSlot && activeTable) {
                    if (__atomic_load_n(&g_tmpHitLogCount, __ATOMIC_RELAXED) < 20) {
                        LONG hits = InterlockedIncrement(&g_tmpHitLogCount);
                        if (hits <= 20) {
                            std::string n8 = Utf16ToUtf8Preview(
                                reinterpret_cast<const uint16_t*>(match.objName.data()),
                                static_cast<int32_t>(match.objName.size()), 32);
                            std::string o8 = Utf16ToUtf8Preview(chars, len, 48);
                            std::string z8 = Utf16ToUtf8Preview(
                                reinterpret_cast<const uint16_t*>(trView.data()),
                                static_cast<int32_t>(trView.size()), 48);
                            LogLine("[UI-TMP set_text] HIT #%ld (%s) go=\"%s\" \"%s\" -> \"%s\"",
                                    hits, loc == PatchLocale::ZhTw ? "zh_tw" : "zh_cn",
                                    n8.c_str(), o8.c_str(), z8.c_str());
                        }
                    }
                    Il2CppString* rep = GetOrCreateCachedString(snap, *activeTable, activeSlot);
                    LONG tid = static_cast<LONG>(GetCurrentThreadId());
                    __atomic_store_n(&g_applyTmpThreadId, tid, __ATOMIC_RELEASE);
                    {
                        OrigCallScope origScope("TmpSetText:orig");
                        g_origTmpSetText(self, rep ? rep : value, method);
                    }
                    __atomic_store_n(&g_applyTmpThreadId, 0, __ATOMIC_RELEASE);
                    return;
                }
                OrigCallScope origScope("TmpSetText:orig");
                g_origTmpSetText(self, value, method);
                return;
            }

            std::u16string wmObjName;
            if (IsVersionWatermarkCandidate(self, chars, len, wmObjName)) {
                bool patchEnabled = (__atomic_load_n(&g_enabled, __ATOMIC_RELAXED) != 0);
                PatchLocale loc = patchEnabled ? GetActivePatchLocaleFast() : PatchLocale::None;
                std::u16string origCopy(curView);
                std::u16string watermarkText = BuildWatermarkText(origCopy, snap, loc, patchEnabled);
                bool hasWatermark = (watermarkText != origCopy);
                std::u16string appliedCopy = hasWatermark ? watermarkText : std::u16string();
                TrackTmpObject(self, std::move(origCopy), std::move(wmObjName), appliedCopy, true);
                if (hasWatermark) {
                    LogWatermarkHit("set_text", loc, chars, len, appliedCopy);
                    Il2CppString* rep = (appliedCopy.size() <= static_cast<size_t>(INT32_MAX))
                        ? g_il2cpp.string_new_utf16(
                              reinterpret_cast<const uint16_t*>(appliedCopy.data()),
                              static_cast<int32_t>(appliedCopy.size()))
                        : nullptr;
                    LONG tid = static_cast<LONG>(GetCurrentThreadId());
                    __atomic_store_n(&g_applyTmpThreadId, tid, __ATOMIC_RELEASE);
                    {
                        OrigCallScope origScope("TmpSetText:orig");
                        g_origTmpSetText(self, rep ? rep : value, method);
                    }
                    __atomic_store_n(&g_applyTmpThreadId, 0, __ATOMIC_RELEASE);
                    return;
                }
                OrigCallScope origScope("TmpSetText:orig");
                g_origTmpSetText(self, value, method);
                return;
            }
        }
    }

    if (MaybeTrackedTmp(self)) {
        HandleNonCandidateTrackedTmp(self, curView);
    }
    {
        OrigCallScope origScope("TmpSetText:orig");
        g_origTmpSetText(self, value, method);
    }
}

void Hook_TmpOnDestroy(void* self, const MethodInfo* method) {
    ActiveHookScope hookScope("TmpOnDestroy");
    if (MaybeTrackedTmp(self)) {
        UntrackTmpIfPresent(self);
    }
    OrigCallScope origScope("TmpOnDestroy:orig");
    g_origTmpOnDestroy(self, method);
}

// ----------------------------------------------------------------------------
// IL2CPP Metadata Inspection
// ----------------------------------------------------------------------------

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
        void* rawPtr = IsReadableAddress(m, sizeof(void*)) ? *reinterpret_cast<void* const*>(m) : nullptr;
        void* gaPtr = GetMethodPointerChecked(m);

        std::string params;
        for (uint32_t i = 0; i < pcount; ++i) {
            const char* pname = g_il2cpp.method_get_param_name(m, i);
            if (i > 0) {
                params += ", ";
            }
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
    g_msgValueSize = g_msgIsValueType ? g_il2cpp.class_value_size(cls, nullptr) : 0;
    LogLine("[Inspect] LocalizedMessage is_valuetype=%d value_size=%d",
            g_msgIsValueType ? 1 : 0, g_msgValueSize);

    int32_t exactIdOffset = -1;
    int32_t altIdOffset = -1;
    int32_t fallbackFirstStringOffset = -1;
    void* iter = nullptr;
    while (FieldInfo* f = g_il2cpp.class_get_fields(cls, &iter)) {
        int32_t flags = g_il2cpp.field_get_flags(f);
        const char* fname = g_il2cpp.field_get_name(f);
        size_t off = g_il2cpp.field_get_offset(f);
        const Il2CppType* ftype = g_il2cpp.field_get_type(f);
        int tcode = ftype ? g_il2cpp.type_get_type(ftype) : -1;

        if (flags & (kFieldAttrStatic | kFieldAttrLiteral)) {
            LogLine("[Field] LocalizedMessage::%s static/literal flags=0x%X skipped",
                    fname ? fname : "?", static_cast<unsigned>(flags));
            continue;
        }
        LogLine("[Field] LocalizedMessage::%s offset=%zu (0x%zX) type=0x%X",
                fname ? fname : "?", off, off, tcode);
        if (off < 16) {
            continue;
        }
        if (tcode == kIl2CppTypeBoolean && fname && strcmp(fname, "HiddenInThisBuild") == 0) {
            g_msgHiddenOffsetBoxed = static_cast<int32_t>(off);
            continue;
        }
        if (tcode != kIl2CppTypeString) {
            continue;
        }
        if (fname) {
            if (strcmp(fname, "Id") == 0) {
                exactIdOffset = static_cast<int32_t>(off);
            } else if (strcmp(fname, "English") == 0) {
                g_msgEnglishOffsetBoxed = static_cast<int32_t>(off);
            } else if (altIdOffset < 0 &&
                       (strcmp(fname, "_id") == 0 || strcmp(fname, "m_id") == 0 || strcmp(fname, "id") == 0)) {
                altIdOffset = static_cast<int32_t>(off);
            }
        }
        if (fallbackFirstStringOffset < 0) {
            fallbackFirstStringOffset = static_cast<int32_t>(off);
        }
    }

    if (exactIdOffset >= 0) {
        g_msgIdOffsetBoxed = exactIdOffset;
    } else if (altIdOffset >= 0) {
        g_msgIdOffsetBoxed = altIdOffset;
    } else {
        g_msgIdOffsetBoxed = fallbackFirstStringOffset;
    }

    if (g_msgIdOffsetBoxed >= 16) {
        g_msgIdOffsetUnboxed = g_msgIdOffsetBoxed - 16;
    }
    LogLine("[Inspect] Selected offsets: Id(boxed=%d, unboxed=%d) English=%d HiddenInThisBuild=%d",
            g_msgIdOffsetBoxed, g_msgIdOffsetUnboxed, g_msgEnglishOffsetBoxed, g_msgHiddenOffsetBoxed);
}

void ResolveLanguageEnum(Il2CppClass* langCls) {
    if (!langCls) {
        LogLineFlush("[Inspect] Moon.Forsaken.Language NOT FOUND");
        return;
    }
    void* iter = nullptr;
    while (FieldInfo* f = g_il2cpp.class_get_fields(langCls, &iter)) {
        const char* fname = g_il2cpp.field_get_name(f);
        if (!fname || strcmp(fname, "value__") == 0) {
            continue;
        }
        int32_t flags = g_il2cpp.field_get_flags(f);
        if ((flags & kFieldAttrStatic) == 0) {
            continue;
        }
        int32_t val = 0;
        g_il2cpp.field_static_get_value(f, &val);
        LogLine("[Enum] Language::%s = %d", fname, val);
        if (strcmp(fname, "SimplifiedChinese") == 0) {
            g_zhCnLang = val;
        } else if (strcmp(fname, "TraditionalChinese") == 0) {
            g_zhTwLang = val;
        }
    }
    LogLine("[Inspect] Resolved SimplifiedChinese = %d, TraditionalChinese = %d", g_zhCnLang, g_zhTwLang);
}

void InvokeRefreshBindings() {
    if (!g_domain || !g_il2cpp.runtime_invoke) {
        return;
    }
    DWORD curTid = GetCurrentThreadId();
    DWORD mainTid = static_cast<DWORD>(__atomic_load_n(&g_mainThreadId, __ATOMIC_ACQUIRE));
    if (mainTid != 0 && curTid != mainTid) {
        return;
    }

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
    LARGE_INTEGER qpcStart{}, qpcEnd{}, qpcFreq{};
    QueryPerformanceCounter(&qpcStart);
    Il2CppObject* exc = nullptr;
    {
        OrigCallScope origScope("InvokeRefreshBindings:il2cpp");
        g_il2cpp.runtime_invoke(target, isStatic ? nullptr : sys, nullptr, &exc);
    }
    QueryPerformanceCounter(&qpcEnd);
    QueryPerformanceFrequency(&qpcFreq);
    double ms = qpcFreq.QuadPart > 0
        ? (static_cast<double>(qpcEnd.QuadPart - qpcStart.QuadPart) * 1000.0 / static_cast<double>(qpcFreq.QuadPart))
        : 0.0;
    LogLine("[Refresh] Invoked %s (static=%d, inst=%p), exc=%p (%.2fms)",
            g_il2cpp.method_get_name(target), isStatic ? 1 : 0, sys, exc, ms);
}

// ----------------------------------------------------------------------------
// Lazy USER32 Resolution & Main-Thread Window Subclassing
// ----------------------------------------------------------------------------

bool EnsureUser32Api() {
    if (g_user32.call_window_proc_w && g_user32.set_window_long_ptr_w &&
        g_user32.get_window_long_ptr_w && g_user32.enum_thread_windows &&
        g_user32.get_class_name_w && g_user32.get_window_thread_process_id &&
        g_user32.def_window_proc_w) {
        return true;
    }
    HMODULE u32 = GetModuleHandleW(L"user32.dll");
    if (!u32) {
        u32 = LoadLibraryExW(L"user32.dll", nullptr, LOAD_LIBRARY_SEARCH_SYSTEM32);
    }
    if (!u32) {
        return false;
    }
    g_user32.enum_thread_windows = reinterpret_cast<FnEnumThreadWindows>(GetProcAddress(u32, "EnumThreadWindows"));
    g_user32.get_class_name_w = reinterpret_cast<FnGetClassNameW>(GetProcAddress(u32, "GetClassNameW"));
    g_user32.get_window_thread_process_id = reinterpret_cast<FnGetWindowThreadProcessId>(GetProcAddress(u32, "GetWindowThreadProcessId"));
    g_user32.get_window_long_ptr_w = reinterpret_cast<FnGetWindowLongPtrW>(GetProcAddress(u32, "GetWindowLongPtrW"));
    g_user32.set_window_long_ptr_w = reinterpret_cast<FnSetWindowLongPtrW>(GetProcAddress(u32, "SetWindowLongPtrW"));
    g_user32.call_window_proc_w = reinterpret_cast<FnCallWindowProcW>(GetProcAddress(u32, "CallWindowProcW"));
    g_user32.def_window_proc_w = reinterpret_cast<FnDefWindowProcW>(GetProcAddress(u32, "DefWindowProcW"));
    return g_user32.call_window_proc_w && g_user32.set_window_long_ptr_w &&
           g_user32.get_window_long_ptr_w && g_user32.enum_thread_windows &&
           g_user32.get_class_name_w && g_user32.get_window_thread_process_id &&
           g_user32.def_window_proc_w;
}

constexpr UINT_PTR kWndProbeMagicW = 0x4E524657u;
constexpr LPARAM kWndProbeMagicL = 0x50524F42u;

LRESULT CALLBACK HookedWndProc(HWND hwnd, UINT msg, WPARAM wParam, LPARAM lParam) {
    if (msg == WM_NULL &&
        wParam == static_cast<WPARAM>(kWndProbeMagicW) &&
        lParam == kWndProbeMagicL &&
        __atomic_load_n(&g_wndProbeInChain, __ATOMIC_ACQUIRE) == 1) {
        __atomic_store_n(&g_wndProbeInChain, 2, __ATOMIC_RELEASE);
        return 0;
    }

    if (msg == WM_KEYDOWN && (lParam & (1LL << 30)) == 0 &&
        __atomic_load_n(&g_stopRequested, __ATOMIC_RELAXED) == 0) {
        if (wParam == VK_F8) {
            LONG next = InterlockedXor(&g_enabled, 1) ^ 1;
            __atomic_store_n(&g_pendingF8Log, next + 1, __ATOMIC_RELEASE);
            __atomic_fetch_or(&g_pendingRefresh, kPendingRefreshBindings | kPendingRefreshTmp, __ATOMIC_RELEASE);
        } else if (wParam == VK_F9) {
            if (InterlockedCompareExchange(&g_reloadInFlight, 1, 0) == 0) {
                HANDLE hThread = CreateThread(nullptr, 0, ReloadJsonWorkerThread, nullptr, 0, nullptr);
                if (hThread) {
                    HANDLE prev = reinterpret_cast<HANDLE>(
                        InterlockedExchangePointer(reinterpret_cast<PVOID volatile*>(&g_reloadThread), hThread));
                    if (prev) {
                        CloseHandle(prev);
                    }
                } else {
                    __atomic_store_n(&g_reloadInFlight, 0, __ATOMIC_RELEASE);
                }
            }
        }
    }

    WNDPROC orig = reinterpret_cast<WNDPROC>(
        InterlockedCompareExchangePointer(reinterpret_cast<PVOID volatile*>(&g_origWndProc), nullptr, nullptr));
    if (orig && orig != HookedWndProc && g_user32.call_window_proc_w) {
        return g_user32.call_window_proc_w(orig, hwnd, msg, wParam, lParam);
    }
    if (g_user32.def_window_proc_w) {
        return g_user32.def_window_proc_w(hwnd, msg, wParam, lParam);
    }
    return 0;
}

struct EnumThreadWinCtx {
    DWORD mainTid;
    HWND unityWnd;
};

BOOL CALLBACK EnumThreadWinProc(HWND hwnd, LPARAM lParam) {
    auto* ctx = reinterpret_cast<EnumThreadWinCtx*>(lParam);
    if (!g_user32.get_window_thread_process_id || !g_user32.get_class_name_w) {
        return FALSE;
    }
    DWORD tid = g_user32.get_window_thread_process_id(hwnd, nullptr);
    if (tid != ctx->mainTid) {
        return TRUE;
    }
    WCHAR clsName[128] = {};
    if (g_user32.get_class_name_w(hwnd, clsName, 128) > 0 && wcscmp(clsName, L"UnityWndClass") == 0) {
        ctx->unityWnd = hwnd;
        return FALSE;
    }
    return TRUE;
}

void TryAttachWindowHotkeyHookOnMainThread() {
    if (__atomic_load_n(&g_wndProcAttached, __ATOMIC_RELAXED) != 0) {
        return;
    }
    LONG attempts = __atomic_load_n(&g_wndProbeAttempts, __ATOMIC_RELAXED);
    ULONGLONG intervalMs = (attempts < 40) ? 250ULL : 2000ULL;
    ULONGLONG now = GetTickCount64();
    LONG64 lastTick = __atomic_load_n(&g_lastWndProbeTick, __ATOMIC_RELAXED);
    if (lastTick != 0 && now >= static_cast<ULONGLONG>(lastTick) &&
        (now - static_cast<ULONGLONG>(lastTick)) < intervalMs) {
        return;
    }
    __atomic_store_n(&g_lastWndProbeTick, static_cast<LONG64>(now), __ATOMIC_RELAXED);
    attempts = InterlockedIncrement(&g_wndProbeAttempts);

    if (!EnsureUser32Api()) {
        return;
    }
    DWORD mainTid = static_cast<DWORD>(__atomic_load_n(&g_mainThreadId, __ATOMIC_ACQUIRE));
    if (mainTid == 0) {
        return;
    }
    EnumThreadWinCtx ctx{mainTid, nullptr};
    g_user32.enum_thread_windows(mainTid, EnumThreadWinProc, reinterpret_cast<LPARAM>(&ctx));
    HWND hwnd = ctx.unityWnd;
    if (!hwnd) {
        if (attempts == 40) {
            LogLineFlush("[Window] Still waiting for UnityWndClass on main thread after 10s; backing off probe to 2000ms");
        }
        return;
    }

    LONG_PTR currentProc = g_user32.get_window_long_ptr_w(hwnd, GWLP_WNDPROC);
    if (currentProc == 0) {
        return;
    }
    if (currentProc == reinterpret_cast<LONG_PTR>(HookedWndProc)) {
        InterlockedExchangePointer(
            reinterpret_cast<PVOID volatile*>(&g_gameHwnd),
            reinterpret_cast<PVOID>(hwnd));
        __atomic_store_n(&g_lastWndVerifyTick, static_cast<LONG64>(now), __ATOMIC_RELAXED);
        __atomic_store_n(&g_wndProbeAttempts, 0, __ATOMIC_RELAXED);
        __atomic_store_n(&g_wndOverlayChainLogged, 0, __ATOMIC_RELEASE);
        __atomic_store_n(&g_wndProcAttached, 1, __ATOMIC_RELEASE);
        return;
    }

    InterlockedExchangePointer(
        reinterpret_cast<PVOID volatile*>(&g_origWndProc),
        reinterpret_cast<PVOID>(currentProc));
    SetLastError(0);
    LONG_PTR prev = g_user32.set_window_long_ptr_w(
        hwnd, GWLP_WNDPROC, reinterpret_cast<LONG_PTR>(HookedWndProc));
    if (prev != 0 || GetLastError() == 0) {
        InterlockedExchangePointer(
            reinterpret_cast<PVOID volatile*>(&g_origWndProc),
            reinterpret_cast<PVOID>(prev));
        InterlockedExchangePointer(
            reinterpret_cast<PVOID volatile*>(&g_gameHwnd),
            reinterpret_cast<PVOID>(hwnd));
        __atomic_store_n(&g_lastWndVerifyTick, static_cast<LONG64>(now), __ATOMIC_RELAXED);
        __atomic_store_n(&g_wndProbeAttempts, 0, __ATOMIC_RELAXED);
        __atomic_store_n(&g_wndOverlayChainLogged, 0, __ATOMIC_RELEASE);
        __atomic_store_n(&g_wndProcAttached, 1, __ATOMIC_RELEASE);
        LogLineFlush("[Window] Subclassed UnityWndClass HWND=%p on main thread for F8/F9 hotkeys", hwnd);
    } else {
        InterlockedExchangePointer(
            reinterpret_cast<PVOID volatile*>(&g_origWndProc),
            nullptr);
    }
}

void DrainPendingMainThreadActions() {
    if (InterlockedCompareExchange(&g_inMainDrain, 1, 0) != 0) {
        return;
    }

    LONG f8Log = __atomic_exchange_n(&g_pendingF8Log, 0, __ATOMIC_ACQ_REL);
    if (f8Log != 0) {
        LogLine("[Hotkey F8] Patch enabled = %ld", f8Log - 1);
    }

    LONG refreshFlags = __atomic_exchange_n(&g_pendingRefresh, 0, __ATOMIC_ACQ_REL);
    if (refreshFlags & kPendingRefreshSwapSnapshot) {
        PatchSnapshot* staged = __atomic_exchange_n(&g_stagedSnapshot, nullptr, __ATOMIC_ACQ_REL);
        if (staged) {
            __atomic_store_n(&g_activeSnapshot, staged, __ATOMIC_RELEASE);
            __atomic_store_n(
                &g_patchEntryTotal,
                static_cast<LONG>(staged->totalEntries > 0x7FFFFFFFull ? 0x7FFFFFFFull : staged->totalEntries),
                __ATOMIC_RELEASE);
        }
    }
    if (refreshFlags & kPendingRefreshBindings) {
        InvokeRefreshBindings();
    }
    if (refreshFlags & kPendingRefreshTmp) {
        RefreshTrackedTmpTexts((refreshFlags & kPendingRefreshTmpRelookup) != 0);
    }

    __atomic_store_n(&g_inMainDrain, 0, __ATOMIC_RELEASE);
}

void TryFallbackInitOnMessagePumpTick() {
    DWORD curTid = GetCurrentThreadId();
    ULONGLONG now = GetTickCount64();
    LONG64 lastProbe = __atomic_load_n(&g_lastFallbackProbeTick, __ATOMIC_RELAXED);
    LONG nonMainTid = __atomic_load_n(&g_fallbackNonMainTid, __ATOMIC_RELAXED);
    bool bypassCooldownForDifferentTid =
        (nonMainTid != 0 && static_cast<DWORD>(nonMainTid) != curTid);

    if (!bypassCooldownForDifferentTid &&
        lastProbe != 0 &&
        now >= static_cast<ULONGLONG>(lastProbe) &&
        (now - static_cast<ULONGLONG>(lastProbe)) < 50ULL) {
        return;
    }
    if (!__atomic_compare_exchange_n(
            &g_lastFallbackProbeTick,
            &lastProbe,
            static_cast<LONG64>(now),
            false,
            __ATOMIC_ACQ_REL,
            __ATOMIC_RELAXED)) {
        return;
    }
    InterlockedIncrement(&g_fallbackProbeTicks);

    if (g_patchReadyEvent && WaitForSingleObject(g_patchReadyEvent, 0) != WAIT_OBJECT_0) {
        return;
    }

    HMODULE ga = GetModuleHandleW(L"GameAssembly.dll");
    if (!ga) {
        return;
    }

    auto domGet = reinterpret_cast<FnDomainGet>(GetProcAddress(ga, "il2cpp_domain_get"));
    auto domGetAsms = reinterpret_cast<FnDomainGetAssemblies>(GetProcAddress(ga, "il2cpp_domain_get_assemblies"));
    auto asmGetImg = reinterpret_cast<FnAssemblyGetImage>(GetProcAddress(ga, "il2cpp_assembly_get_image"));
    auto imgGetName = reinterpret_cast<FnImageGetName>(GetProcAddress(ga, "il2cpp_image_get_name"));
    auto threadCurrent = reinterpret_cast<FnThreadCurrent>(GetProcAddress(ga, "il2cpp_thread_current"));
    if (!domGet || !domGetAsms || !asmGetImg || !imgGetName) {
        return;
    }

    Il2CppDomain* dom = domGet();
    if (!dom) {
        return;
    }

    if (threadCurrent && threadCurrent() == nullptr) {
        __atomic_store_n(&g_fallbackNonMainTid, static_cast<LONG>(curTid), __ATOMIC_RELEASE);
        return;
    }
    if (nonMainTid != 0) {
        __atomic_store_n(&g_fallbackNonMainTid, 0, __ATOMIC_RELEASE);
    }

    size_t asmCount = 0;
    const Il2CppAssembly** asms = domGetAsms(dom, &asmCount);
    bool hasForsaken = false;
    if (asms && asmCount > 0) {
        for (size_t i = 0; i < asmCount; ++i) {
            const Il2CppImage* img = asmGetImg(asms[i]);
            const char* iname = img ? imgGetName(img) : nullptr;
            if (iname && StrIContains(iname, "__forsaken")) {
                hasForsaken = true;
                break;
            }
        }
    }
    __atomic_store_n(
        &g_fallbackLastAsmCount,
        static_cast<LONG>(asmCount > 0x7FFFFFFFull ? 0x7FFFFFFFull : asmCount),
        __ATOMIC_RELEASE);
    __atomic_store_n(&g_fallbackLastHasForsaken, hasForsaken ? 1 : 0, __ATOMIC_RELEASE);

    if (!hasForsaken) {
        return;
    }

    bool hasUnityWnd = false;
    if (EnsureUser32Api()) {
        EnumThreadWinCtx ctx{curTid, nullptr};
        g_user32.enum_thread_windows(curTid, EnumThreadWinProc, reinterpret_cast<LPARAM>(&ctx));
        hasUnityWnd = (ctx.unityWnd != nullptr);
    }
    if (!hasUnityWnd) {
        LONG64 readySince = __atomic_load_n(&g_fallbackReadySinceTick, __ATOMIC_RELAXED);
        if (readySince == 0) {
            __atomic_compare_exchange_n(
                &g_fallbackReadySinceTick,
                &readySince,
                static_cast<LONG64>(now),
                false,
                __ATOMIC_ACQ_REL,
                __ATOMIC_RELAXED);
            return;
        }
        if (now >= static_cast<ULONGLONG>(readySince) &&
            (now - static_cast<ULONGLONG>(readySince)) < 5000ULL) {
            return;
        }
    }

    if (InterlockedCompareExchange(&g_il2cppInitDone, 1, 0) == 0) {
        InterlockedCompareExchangePointer(
            reinterpret_cast<PVOID volatile*>(&g_gameAssemblyModule), ga, nullptr);
        LogLineFlush(
            "[Init] Fallback via main-thread message pump (MelonLoader/proxy coexistence; tid=%lu, hasUnityWnd=%d, asms=%zu)",
            static_cast<unsigned long>(curTid),
            hasUnityWnd ? 1 : 0,
            asmCount);
        OnIl2CppInitializedOnMainThread(true);
    }
}

void OnMainThreadMessagePumpTick() {
    if (__atomic_load_n(&g_stopRequested, __ATOMIC_RELAXED) != 0) {
        return;
    }
    if (__atomic_load_n(&g_il2cppInitDone, __ATOMIC_ACQUIRE) == 0) {
        TryFallbackInitOnMessagePumpTick();
        return;
    }
    if (__atomic_load_n(&g_il2cppInitReady, __ATOMIC_ACQUIRE) == 0) {
        return;
    }
    DWORD mainTid = static_cast<DWORD>(__atomic_load_n(&g_mainThreadId, __ATOMIC_ACQUIRE));
    if (mainTid == 0 || GetCurrentThreadId() != mainTid) {
        return;
    }
    LONG wndAttached = __atomic_load_n(&g_wndProcAttached, __ATOMIC_ACQUIRE);
    if (wndAttached == 0) {
        TryAttachWindowHotkeyHookOnMainThread();
    } else if (wndAttached == 1) {
        ULONGLONG now = GetTickCount64();
        LONG64 lastVerify = __atomic_load_n(&g_lastWndVerifyTick, __ATOMIC_RELAXED);
        if (lastVerify == 0 || now < static_cast<ULONGLONG>(lastVerify) ||
            (now - static_cast<ULONGLONG>(lastVerify)) >= 2000ULL) {
            __atomic_store_n(&g_lastWndVerifyTick, static_cast<LONG64>(now), __ATOMIC_RELAXED);
            HWND trackedHwnd = reinterpret_cast<HWND>(
                InterlockedCompareExchangePointer(reinterpret_cast<PVOID volatile*>(&g_gameHwnd), nullptr, nullptr));
            LONG_PTR curProc = (trackedHwnd && g_user32.get_window_long_ptr_w)
                ? g_user32.get_window_long_ptr_w(trackedHwnd, GWLP_WNDPROC)
                : 0;
            if (curProc != reinterpret_cast<LONG_PTR>(HookedWndProc)) {
                bool stillInChain = false;
                LONG_PTR savedOrig = reinterpret_cast<LONG_PTR>(
                    InterlockedCompareExchangePointer(reinterpret_cast<PVOID volatile*>(&g_origWndProc), nullptr, nullptr));
                if (curProc != 0 && curProc != savedOrig && g_user32.call_window_proc_w) {
                    __atomic_store_n(&g_wndProbeInChain, 1, __ATOMIC_RELEASE);
                    g_user32.call_window_proc_w(
                        reinterpret_cast<WNDPROC>(curProc),
                        trackedHwnd,
                        WM_NULL,
                        static_cast<WPARAM>(kWndProbeMagicW),
                        kWndProbeMagicL);
                    stillInChain = (__atomic_exchange_n(&g_wndProbeInChain, 0, __ATOMIC_ACQ_REL) == 2);
                }
                if (stillInChain) {
                    if (InterlockedCompareExchange(&g_wndOverlayChainLogged, 1, 0) == 0) {
                        LogLine("[Window] UnityWndClass WndProc (%p) wraps HookedWndProc; hotkeys remain active",
                                reinterpret_cast<void*>(curProc));
                    }
                } else {
                    LogLineFlush("[Window] UnityWndClass WndProc missing/changed (hwnd=%p curProc=%p); re-attaching",
                                 trackedHwnd, reinterpret_cast<void*>(curProc));
                    InterlockedExchangePointer(reinterpret_cast<PVOID volatile*>(&g_gameHwnd), nullptr);
                    InterlockedExchangePointer(reinterpret_cast<PVOID volatile*>(&g_origWndProc), nullptr);
                    __atomic_store_n(&g_wndOverlayChainLogged, 0, __ATOMIC_RELEASE);
                    __atomic_store_n(&g_wndProbeAttempts, 0, __ATOMIC_RELAXED);
                    __atomic_store_n(&g_lastWndProbeTick, 0, __ATOMIC_RELAXED);
                    __atomic_store_n(&g_wndProcAttached, 0, __ATOMIC_RELEASE);
                    TryAttachWindowHotkeyHookOnMainThread();
                }
            }
        }
    }
    if ((__atomic_load_n(&g_pendingF8Log, __ATOMIC_RELAXED) |
         __atomic_load_n(&g_pendingRefresh, __ATOMIC_RELAXED)) != 0) {
        DrainPendingMainThreadActions();
    }
}

// ----------------------------------------------------------------------------
// UnityPlayer.dll Message Pump & Early Bootstrap IAT Hooks
// ----------------------------------------------------------------------------

BOOL WINAPI Hook_PeekMessageW(LPMSG lpMsg, HWND hWnd, UINT wMsgFilterMin, UINT wMsgFilterMax, UINT wRemoveMsg) {
    FnPeekMessageW orig = reinterpret_cast<FnPeekMessageW>(
        __atomic_load_n(&g_origPeekMessageW, __ATOMIC_ACQUIRE));
    BOOL res = orig ? orig(lpMsg, hWnd, wMsgFilterMin, wMsgFilterMax, wRemoveMsg) : FALSE;
    DWORD mainTid = static_cast<DWORD>(__atomic_load_n(&g_mainThreadId, __ATOMIC_ACQUIRE));
    if (mainTid == 0 || GetCurrentThreadId() == mainTid) {
        OnMainThreadMessagePumpTick();
    }
    return res;
}

BOOL WINAPI Hook_PeekMessageA(LPMSG lpMsg, HWND hWnd, UINT wMsgFilterMin, UINT wMsgFilterMax, UINT wRemoveMsg) {
    FnPeekMessageA orig = reinterpret_cast<FnPeekMessageA>(
        __atomic_load_n(&g_origPeekMessageA, __ATOMIC_ACQUIRE));
    BOOL res = orig ? orig(lpMsg, hWnd, wMsgFilterMin, wMsgFilterMax, wRemoveMsg) : FALSE;
    DWORD mainTid = static_cast<DWORD>(__atomic_load_n(&g_mainThreadId, __ATOMIC_ACQUIRE));
    if (mainTid == 0 || GetCurrentThreadId() == mainTid) {
        OnMainThreadMessagePumpTick();
    }
    return res;
}

BOOL WINAPI Hook_GetMessageW(LPMSG lpMsg, HWND hWnd, UINT wMsgFilterMin, UINT wMsgFilterMax) {
    FnGetMessageW orig = reinterpret_cast<FnGetMessageW>(
        __atomic_load_n(&g_origGetMessageW, __ATOMIC_ACQUIRE));
    BOOL res = orig ? orig(lpMsg, hWnd, wMsgFilterMin, wMsgFilterMax) : FALSE;
    DWORD mainTid = static_cast<DWORD>(__atomic_load_n(&g_mainThreadId, __ATOMIC_ACQUIRE));
    if (mainTid == 0 || GetCurrentThreadId() == mainTid) {
        OnMainThreadMessagePumpTick();
    }
    return res;
}

struct IatPatchEntry {
    const char* funcName;
    PVOID hookFn;
    PVOID volatile* origSlot;
    bool patched;
};

bool IsLoaderDllName(const char* dllName) {
    if (!dllName) {
        return false;
    }
    return _stricmp(dllName, "KERNEL32.dll") == 0 ||
           _strnicmp(dllName, "api-ms-win-core-libraryloader-", 30) == 0;
}

bool IsUser32DllName(const char* dllName) {
    return dllName && _stricmp(dllName, "USER32.dll") == 0;
}

size_t PatchModuleIat(HMODULE mod, bool (*dllMatch)(const char*), IatPatchEntry* entries, size_t entryCount) {
    uintptr_t baseAddr = 0;
    uintptr_t endAddr = 0;
    if (!GetModulePeRange(mod, baseAddr, endAddr)) {
        return 0;
    }
    const auto* base = reinterpret_cast<const uint8_t*>(mod);
    const auto* dos = reinterpret_cast<const IMAGE_DOS_HEADER*>(base);
    const auto* nt = reinterpret_cast<const IMAGE_NT_HEADERS64*>(base + dos->e_lfanew);

    const IMAGE_DATA_DIRECTORY& impDir = nt->OptionalHeader.DataDirectory[IMAGE_DIRECTORY_ENTRY_IMPORT];
    if (impDir.VirtualAddress == 0 || impDir.Size < sizeof(IMAGE_IMPORT_DESCRIPTOR)) {
        return 0;
    }

    size_t patchedCount = 0;
    const auto* desc = reinterpret_cast<const IMAGE_IMPORT_DESCRIPTOR*>(base + impDir.VirtualAddress);
    while (desc->Name != 0) {
        const char* dllName = reinterpret_cast<const char*>(base + desc->Name);
        if (dllMatch(dllName) && desc->OriginalFirstThunk != 0 && desc->FirstThunk != 0) {
            const auto* origThunk = reinterpret_cast<const IMAGE_THUNK_DATA64*>(base + desc->OriginalFirstThunk);
            auto* iatThunk = reinterpret_cast<IMAGE_THUNK_DATA64*>(
                const_cast<uint8_t*>(base) + desc->FirstThunk);

            while (origThunk->u1.AddressOfData != 0) {
                if (!IMAGE_SNAP_BY_ORDINAL64(origThunk->u1.Ordinal)) {
                    const auto* imp = reinterpret_cast<const IMAGE_IMPORT_BY_NAME*>(
                        base + origThunk->u1.AddressOfData);
                    const char* fnName = reinterpret_cast<const char*>(imp->Name);
                    for (size_t i = 0; i < entryCount; ++i) {
                        if (strcmp(fnName, entries[i].funcName) == 0) {
                            PVOID cur = reinterpret_cast<PVOID>(iatThunk->u1.Function);
                            if (cur != entries[i].hookFn) {
                                InterlockedCompareExchangePointer(entries[i].origSlot, cur, nullptr);
                                DWORD oldProt = 0;
                                if (VirtualProtect(&iatThunk->u1.Function, sizeof(ULONG_PTR), PAGE_READWRITE, &oldProt)) {
                                    InterlockedExchangePointer(
                                        reinterpret_cast<PVOID volatile*>(&iatThunk->u1.Function),
                                        entries[i].hookFn);
                                    DWORD dummy = 0;
                                    VirtualProtect(&iatThunk->u1.Function, sizeof(ULONG_PTR), oldProt, &dummy);
                                    entries[i].patched = true;
                                    ++patchedCount;
                                }
                            } else {
                                entries[i].patched = true;
                            }
                            break;
                        }
                    }
                }
                ++origThunk;
                ++iatThunk;
            }
        }
        ++desc;
    }
    return patchedCount;
}

void RestoreModuleIat(HMODULE mod, bool (*dllMatch)(const char*), const IatPatchEntry* entries, size_t entryCount) {
    uintptr_t baseAddr = 0;
    uintptr_t endAddr = 0;
    if (!GetModulePeRange(mod, baseAddr, endAddr)) {
        return;
    }
    const auto* base = reinterpret_cast<const uint8_t*>(mod);
    const auto* dos = reinterpret_cast<const IMAGE_DOS_HEADER*>(base);
    const auto* nt = reinterpret_cast<const IMAGE_NT_HEADERS64*>(base + dos->e_lfanew);

    const IMAGE_DATA_DIRECTORY& impDir = nt->OptionalHeader.DataDirectory[IMAGE_DIRECTORY_ENTRY_IMPORT];
    if (impDir.VirtualAddress == 0 || impDir.Size < sizeof(IMAGE_IMPORT_DESCRIPTOR)) {
        return;
    }

    const auto* desc = reinterpret_cast<const IMAGE_IMPORT_DESCRIPTOR*>(base + impDir.VirtualAddress);
    while (desc->Name != 0) {
        const char* dllName = reinterpret_cast<const char*>(base + desc->Name);
        if (dllMatch(dllName) && desc->OriginalFirstThunk != 0 && desc->FirstThunk != 0) {
            const auto* origThunk = reinterpret_cast<const IMAGE_THUNK_DATA64*>(base + desc->OriginalFirstThunk);
            auto* iatThunk = reinterpret_cast<IMAGE_THUNK_DATA64*>(
                const_cast<uint8_t*>(base) + desc->FirstThunk);

            while (origThunk->u1.AddressOfData != 0) {
                if (!IMAGE_SNAP_BY_ORDINAL64(origThunk->u1.Ordinal)) {
                    const auto* imp = reinterpret_cast<const IMAGE_IMPORT_BY_NAME*>(
                        base + origThunk->u1.AddressOfData);
                    const char* fnName = reinterpret_cast<const char*>(imp->Name);
                    for (size_t i = 0; i < entryCount; ++i) {
                        if (strcmp(fnName, entries[i].funcName) == 0) {
                            PVOID origVal = __atomic_load_n(entries[i].origSlot, __ATOMIC_ACQUIRE);
                            PVOID cur = reinterpret_cast<PVOID>(iatThunk->u1.Function);
                            if (origVal && cur == entries[i].hookFn) {
                                DWORD oldProt = 0;
                                if (VirtualProtect(&iatThunk->u1.Function, sizeof(ULONG_PTR), PAGE_READWRITE, &oldProt)) {
                                    InterlockedCompareExchangePointer(
                                        reinterpret_cast<PVOID volatile*>(&iatThunk->u1.Function),
                                        origVal,
                                        entries[i].hookFn);
                                    DWORD dummy = 0;
                                    VirtualProtect(&iatThunk->u1.Function, sizeof(ULONG_PTR), oldProt, &dummy);
                                }
                            }
                            break;
                        }
                    }
                }
                ++origThunk;
                ++iatThunk;
            }
        }
        ++desc;
    }
}

uintptr_t Hook_Il2CppInit(const char* domainName) {
    FnIl2CppInit orig = reinterpret_cast<FnIl2CppInit>(
        __atomic_load_n(&g_origIl2CppInit, __ATOMIC_ACQUIRE));
    uintptr_t ret = orig ? orig(domainName) : 0;
    if (InterlockedCompareExchange(&g_il2cppInitDone, 1, 0) == 0) {
        OnIl2CppInitializedOnMainThread(false);
    }
    return ret;
}

uintptr_t Hook_Il2CppInitUtf16(const uint16_t* domainName) {
    FnIl2CppInitUtf16 orig = reinterpret_cast<FnIl2CppInitUtf16>(
        __atomic_load_n(&g_origIl2CppInitUtf16, __ATOMIC_ACQUIRE));
    uintptr_t ret = orig ? orig(domainName) : 0;
    if (InterlockedCompareExchange(&g_il2cppInitDone, 1, 0) == 0) {
        OnIl2CppInitializedOnMainThread(false);
    }
    return ret;
}

void PatchLoaderIatForModule(HMODULE mod);

void OnModuleLoadedByGame(HMODULE hMod) {
    if (!hMod || InterlockedCompareExchange(&g_il2cppInitDone, 0, 0) != 0) {
        return;
    }
    if (InterlockedCompareExchange(&g_unityPlayerIatPatched, 0, 0) == 0) {
        HMODULE up = GetModuleHandleW(L"UnityPlayer.dll");
        if (up && up == hMod && InterlockedCompareExchange(&g_unityPlayerIatPatched, 1, 0) == 0) {
            PatchLoaderIatForModule(up);
            InstallUnityPlayerMessagePumpIatHooks(up);
        }
    }
    if (__atomic_load_n(&g_gameAssemblyModule, __ATOMIC_ACQUIRE) == nullptr) {
        HMODULE ga = GetModuleHandleW(L"GameAssembly.dll");
        if (ga && ga == hMod) {
            InterlockedCompareExchangePointer(
                reinterpret_cast<PVOID volatile*>(&g_gameAssemblyModule), ga, nullptr);
        }
    }
}

HMODULE WINAPI Hook_LoadLibraryW(LPCWSTR lpLibFileName) {
    FnLoadLibraryW orig = reinterpret_cast<FnLoadLibraryW>(
        __atomic_load_n(&g_origLoadLibraryW, __ATOMIC_ACQUIRE));
    if (!orig) {
        HMODULE k32 = GetModuleHandleW(L"kernel32.dll");
        orig = k32 ? reinterpret_cast<FnLoadLibraryW>(GetProcAddress(k32, "LoadLibraryW")) : nullptr;
        if (!orig) {
            return nullptr;
        }
    }
    HMODULE hMod = orig(lpLibFileName);
    OnModuleLoadedByGame(hMod);
    return hMod;
}

HMODULE WINAPI Hook_LoadLibraryExW(LPCWSTR lpLibFileName, HANDLE hFile, DWORD dwFlags) {
    FnLoadLibraryExW orig = reinterpret_cast<FnLoadLibraryExW>(
        __atomic_load_n(&g_origLoadLibraryExW, __ATOMIC_ACQUIRE));
    if (!orig) {
        HMODULE k32 = GetModuleHandleW(L"kernel32.dll");
        orig = k32 ? reinterpret_cast<FnLoadLibraryExW>(GetProcAddress(k32, "LoadLibraryExW")) : nullptr;
        if (!orig) {
            return nullptr;
        }
    }
    HMODULE hMod = orig(lpLibFileName, hFile, dwFlags);
    OnModuleLoadedByGame(hMod);
    return hMod;
}

HMODULE WINAPI Hook_LoadLibraryA(LPCSTR lpLibFileName) {
    FnLoadLibraryA orig = reinterpret_cast<FnLoadLibraryA>(
        __atomic_load_n(&g_origLoadLibraryA, __ATOMIC_ACQUIRE));
    if (!orig) {
        HMODULE k32 = GetModuleHandleW(L"kernel32.dll");
        orig = k32 ? reinterpret_cast<FnLoadLibraryA>(GetProcAddress(k32, "LoadLibraryA")) : nullptr;
        if (!orig) {
            return nullptr;
        }
    }
    HMODULE hMod = orig(lpLibFileName);
    OnModuleLoadedByGame(hMod);
    return hMod;
}

HMODULE WINAPI Hook_LoadLibraryExA(LPCSTR lpLibFileName, HANDLE hFile, DWORD dwFlags) {
    FnLoadLibraryExA orig = reinterpret_cast<FnLoadLibraryExA>(
        __atomic_load_n(&g_origLoadLibraryExA, __ATOMIC_ACQUIRE));
    if (!orig) {
        HMODULE k32 = GetModuleHandleW(L"kernel32.dll");
        orig = k32 ? reinterpret_cast<FnLoadLibraryExA>(GetProcAddress(k32, "LoadLibraryExA")) : nullptr;
        if (!orig) {
            return nullptr;
        }
    }
    HMODULE hMod = orig(lpLibFileName, hFile, dwFlags);
    OnModuleLoadedByGame(hMod);
    return hMod;
}

bool IsGameAssemblyHandle(HMODULE hModule) {
    if (!hModule) {
        return false;
    }
    HMODULE ga = reinterpret_cast<HMODULE>(
        __atomic_load_n(&g_gameAssemblyModule, __ATOMIC_ACQUIRE));
    if (ga) {
        return hModule == ga;
    }
    ga = GetModuleHandleW(L"GameAssembly.dll");
    if (ga) {
        InterlockedCompareExchangePointer(
            reinterpret_cast<PVOID volatile*>(&g_gameAssemblyModule), ga, nullptr);
        return hModule == ga;
    }
    return false;
}

FARPROC WINAPI Hook_GetProcAddress(HMODULE hModule, LPCSTR lpProcName) {
    FnGetProcAddress orig = reinterpret_cast<FnGetProcAddress>(
        __atomic_load_n(&g_origGetProcAddress, __ATOMIC_ACQUIRE));
    if (!orig) {
        HMODULE k32 = GetModuleHandleW(L"kernel32.dll");
        orig = k32 ? reinterpret_cast<FnGetProcAddress>(GetProcAddress(k32, "GetProcAddress")) : nullptr;
        if (!orig) {
            return nullptr;
        }
    }
    FARPROC realFn = orig(hModule, lpProcName);
    if (!realFn || !lpProcName || reinterpret_cast<uintptr_t>(lpProcName) <= 0xFFFFu) {
        return realFn;
    }
    if (InterlockedCompareExchange(&g_il2cppInitDone, 0, 0) != 0) {
        return realFn;
    }
    if (lpProcName[0] != 'i' || strncmp(lpProcName, "il2cpp_init", 11) != 0) {
        return realFn;
    }
    bool isInit = (lpProcName[11] == '\0');
    bool isInitUtf16 = (!isInit && strcmp(lpProcName + 11, "_utf16") == 0);
    if (!isInit && !isInitUtf16) {
        return realFn;
    }
    if (!IsGameAssemblyHandle(hModule)) {
        return realFn;
    }
    if (isInit) {
        InterlockedCompareExchangePointer(
            reinterpret_cast<PVOID volatile*>(&g_origIl2CppInit),
            reinterpret_cast<PVOID>(realFn),
            nullptr);
        return reinterpret_cast<FARPROC>(reinterpret_cast<void*>(&Hook_Il2CppInit));
    }
    InterlockedCompareExchangePointer(
        reinterpret_cast<PVOID volatile*>(&g_origIl2CppInitUtf16),
        reinterpret_cast<PVOID>(realFn),
        nullptr);
    return reinterpret_cast<FARPROC>(reinterpret_cast<void*>(&Hook_Il2CppInitUtf16));
}

void PatchLoaderIatForModule(HMODULE mod) {
    IatPatchEntry entries[] = {
        {"LoadLibraryW", reinterpret_cast<PVOID>(&Hook_LoadLibraryW), reinterpret_cast<PVOID volatile*>(&g_origLoadLibraryW), false},
        {"LoadLibraryExW", reinterpret_cast<PVOID>(&Hook_LoadLibraryExW), reinterpret_cast<PVOID volatile*>(&g_origLoadLibraryExW), false},
        {"LoadLibraryA", reinterpret_cast<PVOID>(&Hook_LoadLibraryA), reinterpret_cast<PVOID volatile*>(&g_origLoadLibraryA), false},
        {"LoadLibraryExA", reinterpret_cast<PVOID>(&Hook_LoadLibraryExA), reinterpret_cast<PVOID volatile*>(&g_origLoadLibraryExA), false},
        {"GetProcAddress", reinterpret_cast<PVOID>(&Hook_GetProcAddress), reinterpret_cast<PVOID volatile*>(&g_origGetProcAddress), false},
    };
    PatchModuleIat(mod, IsLoaderDllName, entries, sizeof(entries) / sizeof(entries[0]));
}

bool InstallUnityPlayerMessagePumpIatHooks(HMODULE unityPlayerMod) {
    if (!unityPlayerMod || InterlockedCompareExchange(&g_msgPumpIatPatched, 1, 0) != 0) {
        return false;
    }
    IatPatchEntry peekEntries[] = {
        {"PeekMessageW", reinterpret_cast<PVOID>(&Hook_PeekMessageW), reinterpret_cast<PVOID volatile*>(&g_origPeekMessageW), false},
        {"PeekMessageA", reinterpret_cast<PVOID>(&Hook_PeekMessageA), reinterpret_cast<PVOID volatile*>(&g_origPeekMessageA), false},
    };
    IatPatchEntry fallbackEntries[] = {
        {"GetMessageW", reinterpret_cast<PVOID>(&Hook_GetMessageW), reinterpret_cast<PVOID volatile*>(&g_origGetMessageW), false},
    };
    size_t patched = PatchModuleIat(unityPlayerMod, IsUser32DllName, peekEntries, sizeof(peekEntries) / sizeof(peekEntries[0]));
    if (patched == 0) {
        patched = PatchModuleIat(unityPlayerMod, IsUser32DllName, fallbackEntries, sizeof(fallbackEntries) / sizeof(fallbackEntries[0]));
    }
    __atomic_store_n(&g_msgPumpPeekWPatched, peekEntries[0].patched ? 1 : 0, __ATOMIC_RELEASE);
    __atomic_store_n(&g_msgPumpPeekAPatched, peekEntries[1].patched ? 1 : 0, __ATOMIC_RELEASE);
    __atomic_store_n(&g_msgPumpGetWPatched, fallbackEntries[0].patched ? 1 : 0, __ATOMIC_RELEASE);
    __atomic_store_n(&g_msgPumpHookCount, static_cast<LONG>(patched), __ATOMIC_RELEASE);
    LogLineFlush(
        "[Window] UnityPlayer.dll IAT message-pump hooks=%zu (PeekMessageW=%d PeekMessageA=%d GetMessageW=%d)",
        patched,
        peekEntries[0].patched ? 1 : 0,
        peekEntries[1].patched ? 1 : 0,
        fallbackEntries[0].patched ? 1 : 0);
    return patched > 0;
}

void InstallBootstrapIatHooks() {
    HMODULE up = GetModuleHandleW(L"UnityPlayer.dll");
    if (up) {
        InterlockedExchange(&g_unityPlayerIatPatched, 1);
        PatchLoaderIatForModule(up);
        InstallUnityPlayerMessagePumpIatHooks(up);
    } else {
        HMODULE exeMod = GetModuleHandleW(nullptr);
        if (exeMod) {
            PatchLoaderIatForModule(exeMod);
        }
    }

    HMODULE ga = GetModuleHandleW(L"GameAssembly.dll");
    if (ga) {
        InterlockedCompareExchangePointer(
            reinterpret_cast<PVOID volatile*>(&g_gameAssemblyModule), ga, nullptr);
    }
}

void RestoreLoaderIatHooks() {
    IatPatchEntry loaderEntries[] = {
        {"LoadLibraryW", reinterpret_cast<PVOID>(&Hook_LoadLibraryW), reinterpret_cast<PVOID volatile*>(&g_origLoadLibraryW), false},
        {"LoadLibraryExW", reinterpret_cast<PVOID>(&Hook_LoadLibraryExW), reinterpret_cast<PVOID volatile*>(&g_origLoadLibraryExW), false},
        {"LoadLibraryA", reinterpret_cast<PVOID>(&Hook_LoadLibraryA), reinterpret_cast<PVOID volatile*>(&g_origLoadLibraryA), false},
        {"LoadLibraryExA", reinterpret_cast<PVOID>(&Hook_LoadLibraryExA), reinterpret_cast<PVOID volatile*>(&g_origLoadLibraryExA), false},
        {"GetProcAddress", reinterpret_cast<PVOID>(&Hook_GetProcAddress), reinterpret_cast<PVOID volatile*>(&g_origGetProcAddress), false},
    };
    if (HMODULE up = GetModuleHandleW(L"UnityPlayer.dll")) {
        RestoreModuleIat(up, IsLoaderDllName, loaderEntries, sizeof(loaderEntries) / sizeof(loaderEntries[0]));
    }
    if (HMODULE exe = GetModuleHandleW(nullptr)) {
        RestoreModuleIat(exe, IsLoaderDllName, loaderEntries, sizeof(loaderEntries) / sizeof(loaderEntries[0]));
    }
}

void RestoreAllIatHooks() {
    IatPatchEntry msgEntries[] = {
        {"PeekMessageW", reinterpret_cast<PVOID>(&Hook_PeekMessageW), reinterpret_cast<PVOID volatile*>(&g_origPeekMessageW), false},
        {"PeekMessageA", reinterpret_cast<PVOID>(&Hook_PeekMessageA), reinterpret_cast<PVOID volatile*>(&g_origPeekMessageA), false},
        {"GetMessageW", reinterpret_cast<PVOID>(&Hook_GetMessageW), reinterpret_cast<PVOID volatile*>(&g_origGetMessageW), false},
    };

    RestoreLoaderIatHooks();
    if (HMODULE up = GetModuleHandleW(L"UnityPlayer.dll")) {
        RestoreModuleIat(up, IsUser32DllName, msgEntries, sizeof(msgEntries) / sizeof(msgEntries[0]));
    }
}

// ----------------------------------------------------------------------------
// Synchronous Main-Thread IL2CPP Initialization
// ----------------------------------------------------------------------------

bool CheckMethodReturnIsVoid(const MethodInfo* m) {
    if (!m || !g_il2cpp.method_get_return_type) {
        return true;
    }
    const Il2CppType* rt = g_il2cpp.method_get_return_type(m);
    return rt && g_il2cpp.type_get_type(rt) == kIl2CppTypeVoid;
}

bool CheckMethodReturnFitsReg(const MethodInfo* m, const char* label, bool fallbackFitsReg = false) {
    if (!m) {
        return false;
    }
    const Il2CppType* rt = g_il2cpp.method_get_return_type
        ? g_il2cpp.method_get_return_type(m)
        : nullptr;
    if (!rt) {
        LogLine("[Inspect] %s ret_valuetype=-1 ret_size=-1 fits_reg=%d (no_ret_type)",
                label, fallbackFitsReg ? 1 : 0);
        return fallbackFitsReg;
    }
    int rtCode = g_il2cpp.type_get_type(rt);
    if (rtCode == kIl2CppTypeVoid) {
        LogLine("[Inspect] %s ret_valuetype=0 ret_size=0 fits_reg=1 (void)", label);
        return true;
    }
    if (!g_il2cpp.class_from_type) {
        LogLine("[Inspect] %s ret_valuetype=-1 ret_size=-1 fits_reg=%d (no_class_from_type rt=0x%X)",
                label, fallbackFitsReg ? 1 : 0, rtCode);
        return fallbackFitsReg;
    }
    Il2CppClass* retCls = g_il2cpp.class_from_type(rt);
    if (!retCls) {
        LogLine("[Inspect] %s ret_valuetype=-1 ret_size=-1 fits_reg=0 (null_ret_class rt=0x%X)",
                label, rtCode);
        return false;
    }
    bool retIsVt = g_il2cpp.class_is_valuetype(retCls);
    int32_t retSize = retIsVt ? g_il2cpp.class_value_size(retCls, nullptr) : 0;
    bool fitsReg = (!retIsVt) ||
                   (retSize == 1 || retSize == 2 || retSize == 4 || retSize == 8);
    LogLine("[Inspect] %s ret_valuetype=%d ret_size=%d fits_reg=%d",
            label, retIsVt ? 1 : 0, retSize, fitsReg ? 1 : 0);
    return fitsReg;
}

bool CreateAndLogHook(void* target, void* detour, void** orig, const char* label) {
    if (!target) {
        return false;
    }
    MH_STATUS st = MH_CreateHook(target, detour, orig);
    LogLine("[MinHook] MH_CreateHook(%s @ %p) -> %d", label, target, static_cast<int>(st));
    return st == MH_OK;
}

void OnIl2CppInitializedOnMainThread(bool viaFallback) {
    if (InterlockedCompareExchange(&g_stopRequested, 0, 0) != 0) {
        return;
    }
    InterlockedExchange(&g_mainThreadId, static_cast<LONG>(GetCurrentThreadId()));

    if (g_patchReadyEvent) {
        DWORD wr = WaitForSingleObject(g_patchReadyEvent, 10000);
        if (wr != WAIT_OBJECT_0) {
            LogLineFlush("[Init] WARNING: WaitForSingleObject(g_patchReadyEvent) returned %lu",
                         static_cast<unsigned long>(wr));
        }
    }

    HMODULE ga = reinterpret_cast<HMODULE>(
        __atomic_load_n(&g_gameAssemblyModule, __ATOMIC_ACQUIRE));
    if (!ga) {
        ga = GetModuleHandleW(L"GameAssembly.dll");
        if (ga) {
            InterlockedCompareExchangePointer(
                reinterpret_cast<PVOID volatile*>(&g_gameAssemblyModule), ga, nullptr);
        }
    }
    if (!ga) {
        LogLineFlush("[Init] ERROR: GameAssembly.dll not found during il2cpp_init");
        EmitPatchStatusFailureOnce("\u672A\u627E\u5230 GameAssembly.dll\u3002");
        return;
    }

    if (!ResolveIl2CppApi(ga)) {
        LogLineFlush("[Init] ERROR: Missing required IL2CPP exports; aborting hooking");
        EmitPatchStatusFailureOnce("GameAssembly.dll \u7F3A\u5C11\u5FC5\u8981\u7684 IL2CPP \u5BFC\u51FA\u63A5\u53E3\u3002");
        return;
    }

    g_domain = g_il2cpp.domain_get();
    if (!g_domain) {
        LogLineFlush("[Init] ERROR: il2cpp_domain_get() returned null; aborting hooking");
        EmitPatchStatusFailureOnce("il2cpp_domain_get() \u8FD4\u56DE\u7A7A\u6307\u9488\u3002");
        return;
    }

    int incGc = g_il2cpp.gc_is_incremental ? (g_il2cpp.gc_is_incremental() ? 1 : 0) : -1;
    LogLine("[Init] MainThread=%lu Domain=%p GCIncremental=%d",
            static_cast<unsigned long>(GetCurrentThreadId()), g_domain, incGc);

    LONG entryCount = __atomic_load_n(&g_patchEntryTotal, __ATOMIC_ACQUIRE);
    if (entryCount <= 0) {
        LogLineFlush("[Init] WARNING: 0 patch entries loaded (missing or corrupt JSON); skipping game hooks (mod inactive)");
        LONG loadSt = __atomic_load_n(&g_patchLoadStatus, __ATOMIC_ACQUIRE);
        if (loadSt == static_cast<LONG>(PatchLoadStatus::MissingJson)) {
            EmitPatchStatusFailureOnce(
                "\u672A\u5728\u6E38\u620F\u6839\u76EE\u5F55\u627E\u5230 runtime_patch_delta.json\uFF08\u8BF7\u786E\u8BA4\u4E0E version.dll \u4E00\u540C\u653E\u5728 NoRestForTheWicked.exe \u540C\u7EA7\u76EE\u5F55\uFF0C\u5207\u52FF\u653E\u8FDB NoRestForTheWicked_Data \u91CC\uFF09\u3002");
        } else if (loadSt == static_cast<LONG>(PatchLoadStatus::CorruptJson)) {
            EmitPatchStatusFailureOnce(
                "runtime_patch_delta.json \u6587\u4EF6\u635F\u574F\u6216 JSON \u683C\u5F0F\u65E0\u6548\uFF0C\u8BF7\u91CD\u65B0\u4E0B\u8F7D\u8986\u76D6\u3002");
        } else {
            EmitPatchStatusFailureOnce(
                "\u8865\u4E01\u6570\u636E\u6761\u76EE\u6570\u4E3A 0\uFF0C\u8BF7\u68C0\u67E5 runtime_patch_delta.json \u662F\u5426\u5B8C\u6574\u3002");
        }
        RestoreLoaderIatHooks();
        return;
    }

    const Il2CppImage* forsakenImg = nullptr;
    const Il2CppImage* tmpImg = nullptr;
    const Il2CppImage* coreImg = nullptr;
    const Il2CppImage* mscorlibImg = nullptr;
    size_t asmCount = 0;
    const Il2CppAssembly** asms = g_il2cpp.domain_get_assemblies(g_domain, &asmCount);
    if (asms && asmCount > 0) {
        for (size_t a = 0; a < asmCount; ++a) {
            const Il2CppImage* img = g_il2cpp.assembly_get_image(asms[a]);
            const char* iname = img ? g_il2cpp.image_get_name(img) : nullptr;
            if (!iname) {
                continue;
            }
            if (!forsakenImg && StrIContains(iname, "__forsaken")) {
                forsakenImg = img;
            } else if (!tmpImg && StrIContains(iname, "Unity.TextMeshPro")) {
                tmpImg = img;
            } else if (!coreImg && StrIContains(iname, "UnityEngine.CoreModule")) {
                coreImg = img;
            } else if (!mscorlibImg && StrIContains(iname, "mscorlib")) {
                mscorlibImg = img;
            }
        }
    }

    if (mscorlibImg) {
        g_stringClass = g_il2cpp.class_from_name(mscorlibImg, "System", "String");
    }
    if (!g_stringClass) {
        Il2CppString* emptyStr = g_il2cpp.string_new_utf16(reinterpret_cast<const uint16_t*>(u""), 0);
        if (emptyStr) {
            g_stringClass = g_il2cpp.object_get_class(reinterpret_cast<Il2CppObject*>(emptyStr));
        }
    }
    LogLine("[Inspect] System.String=%p forsaken=%p tmp=%p core=%p asms=%zu",
            g_stringClass, forsakenImg, tmpImg, coreImg, asmCount);

    if (!forsakenImg || !g_stringClass) {
        LogLineFlush("[Init] ERROR: Required __forsaken image or System.String class missing; skipping hooking");
        EmitPatchStatusFailureOnce(
            "\u672A\u68C0\u6D4B\u5230 Open Beta \u6E38\u620F\u7A0B\u5E8F\u96C6 __forsaken\uFF08\u53EF\u80FD\u5B89\u88C5\u5230\u4E86\u65E7\u7248\u62A2\u5148\u4F53\u9A8C\u5BA2\u6237\u7AEF\u800C\u975E Steam Open Beta \u804C\u4E1A\u516C\u6D4B\u5206\u652F\uFF09\u3002");
        RestoreLoaderIatHooks();
        return;
    }

    Il2CppClass* langCls = g_il2cpp.class_from_name(forsakenImg, "Moon.Forsaken", "Language");
    Il2CppClass* msgCls = g_il2cpp.class_from_name(forsakenImg, "Moon.Forsaken", "LocalizedMessage");
    Il2CppClass* sysCls = g_il2cpp.class_from_name(forsakenImg, "Moon.Forsaken", "LocalizationSystem");
    Il2CppClass* assetCls = g_il2cpp.class_from_name(forsakenImg, "Moon.Forsaken", "LocalizedTextAsset");
    Il2CppClass* locStrCls = g_il2cpp.class_from_name(forsakenImg, "Moon.Forsaken", "LocStr");
    bool locStrFitsReg = false;
    if (locStrCls) {
        bool locStrIsVt = g_il2cpp.class_is_valuetype(locStrCls);
        int32_t locStrSize = locStrIsVt ? g_il2cpp.class_value_size(locStrCls, nullptr) : 0;
        locStrFitsReg = (!locStrIsVt) ||
                        (locStrSize == 1 || locStrSize == 2 || locStrSize == 4 || locStrSize == 8);
        LogLine("[Inspect] LocStr is_valuetype=%d value_size=%d fits_reg=%d",
                locStrIsVt ? 1 : 0, locStrSize, locStrFitsReg ? 1 : 0);
    } else {
        LogLine("[Inspect] Moon.Forsaken.LocStr NOT FOUND");
    }

    ResolveLanguageEnum(langCls);
    if (msgCls) {
        g_localizedMsgClass = msgCls;
        InspectLocalizedMessageFields(msgCls);
    }

    if (g_zhCnLang < 0 && g_zhTwLang < 0) {
        LogLineFlush("[Inspect] WARNING: Neither Language.SimplifiedChinese nor TraditionalChinese resolved");
    } else if (g_zhCnLang < 0 || g_zhTwLang < 0) {
        LogLineFlush("[Inspect] WARNING: Partial language enum resolution (zhCn=%d, zhTw=%d)", g_zhCnLang, g_zhTwLang);
    }

    MH_STATUS mhInit = MH_Initialize();
    LogLine("[MinHook] MH_Initialize() -> %d", static_cast<int>(mhInit));
    if (mhInit != MH_OK && mhInit != MH_ERROR_ALREADY_INITIALIZED) {
        LogLineFlush("[MinHook] ERROR: MH_Initialize failed (%d)", static_cast<int>(mhInit));
        EmitPatchStatusFailureOnce("MinHook \u521D\u59CB\u5316\u5931\u8D25\uFF08error=%d\uFF09\u3002", static_cast<int>(mhInit));
        RestoreLoaderIatHooks();
        return;
    }
    InterlockedExchange(&g_mhInitialized, 1);

    int msgHooks = 0;
    int sysHooks = 0;
    int assetHooks = 0;
    int tmpHooks = 0;

    if (msgCls && g_msgIdOffsetBoxed >= 0) {
        void* iter = nullptr;
        while (const MethodInfo* m = g_il2cpp.class_get_methods(msgCls, &iter)) {
            const char* mname = g_il2cpp.method_get_name(m);
            if (!mname) {
                continue;
            }
            bool isGetRawText = (strcmp(mname, "GetRawText") == 0);
            bool isResolveText = (strcmp(mname, "ResolveText") == 0);
            if (!isGetRawText && !isResolveText) {
                continue;
            }
            uint32_t iflags = 0;
            bool isStatic = (g_il2cpp.method_get_flags(m, &iflags) & kMethodAttrStatic) != 0;
            uint32_t pcount = g_il2cpp.method_get_param_count(m);
            void* target = GetMethodPointerChecked(m);
            if (!target) {
                continue;
            }
            if (g_il2cpp.method_get_return_type) {
                const Il2CppType* rt = g_il2cpp.method_get_return_type(m);
                if (!rt || g_il2cpp.type_get_type(rt) != kIl2CppTypeString) {
                    continue;
                }
            }

            if (isGetRawText) {
                if (!isStatic && pcount == 0 && !g_origMsgGetRawText0) {
                    if (CreateAndLogHook(target, reinterpret_cast<void*>(Hook_MsgGetRawText0),
                                         reinterpret_cast<void**>(&g_origMsgGetRawText0),
                                         "LocalizedMessage::GetRawText()")) {
                        ++msgHooks;
                    }
                } else if (!isStatic && pcount == 1 && !g_origMsgGetRawText1) {
                    if (CreateAndLogHook(target, reinterpret_cast<void*>(Hook_MsgGetRawText1),
                                         reinterpret_cast<void**>(&g_origMsgGetRawText1),
                                         "LocalizedMessage::GetRawText(lang)")) {
                        ++msgHooks;
                    }
                } else if (isStatic && pcount == 1 && !g_origMsgGetRawTextStatic1) {
                    if (CreateAndLogHook(target, reinterpret_cast<void*>(Hook_MsgGetRawTextStatic1),
                                         reinterpret_cast<void**>(&g_origMsgGetRawTextStatic1),
                                         "LocalizedMessage::GetRawText(msg)")) {
                        ++msgHooks;
                    }
                }
            } else if (isResolveText && !isStatic && pcount == 3 &&
                       !g_msgIsValueType && g_msgHiddenOffsetBoxed >= 0 &&
                       !g_origMsgResolveText3) {
                if (CreateAndLogHook(target, reinterpret_cast<void*>(Hook_MsgResolveText3),
                                     reinterpret_cast<void**>(&g_origMsgResolveText3),
                                     "LocalizedMessage::ResolveText(lang,gender,default)")) {
                    ++msgHooks;
                }
            }
        }
    }

    if (sysCls) {
        void* iter = nullptr;
        while (const MethodInfo* m = g_il2cpp.class_get_methods(sysCls, &iter)) {
            const char* mname = g_il2cpp.method_get_name(m);
            if (!mname) {
                continue;
            }
            uint32_t iflags = 0;
            bool isStatic = (g_il2cpp.method_get_flags(m, &iflags) & kMethodAttrStatic) != 0;
            uint32_t pcount = g_il2cpp.method_get_param_count(m);

            if (isStatic && pcount == 0 && strcmp(mname, "Get") == 0) {
                g_sysGetMethod = m;
                g_sysGetPtr = reinterpret_cast<FnSysGet>(GetMethodPointerChecked(m));
            } else if (pcount == 0 && strcmp(mname, "get_ActiveLanguage") == 0) {
                g_getActiveLanguageMethod = m;
                g_getActiveLangIsStatic = isStatic;
                g_getActiveLangRawPtr = GetMethodPointerChecked(m);
            } else if (pcount == 0 && strcmp(mname, "ClearCachesAndRefreshAllBindings") == 0) {
                g_clearCachesMethod = m;
                g_clearCachesIsStatic = isStatic;
            } else if (pcount == 0 && strcmp(mname, "RefreshAllBindings") == 0) {
                g_refreshBindingsMethod = m;
                g_refreshBindingsIsStatic = isStatic;
            } else if (!isStatic && pcount == 1 && strcmp(mname, "set_ActiveLanguage") == 0) {
                void* target = GetMethodPointerChecked(m);
                if (target && !g_origSysSetActiveLang && CheckMethodReturnIsVoid(m)) {
                    if (CreateAndLogHook(target, reinterpret_cast<void*>(Hook_SysSetActiveLang),
                                         reinterpret_cast<void**>(&g_origSysSetActiveLang),
                                         "LocalizationSystem::set_ActiveLanguage")) {
                        ++sysHooks;
                    }
                }
            } else if (strcmp(mname, "GetRawTextForCurrentLanguage") == 0 && g_msgIdOffsetBoxed >= 0) {
                void* target = GetMethodPointerChecked(m);
                if (!target) {
                    continue;
                }
                if (g_il2cpp.method_get_return_type) {
                    const Il2CppType* rt = g_il2cpp.method_get_return_type(m);
                    if (!rt || g_il2cpp.type_get_type(rt) != kIl2CppTypeString) {
                        continue;
                    }
                }
                if (isStatic && pcount == 2 && !g_origSysGetRawForCurrStatic2) {
                    if (CreateAndLogHook(target, reinterpret_cast<void*>(Hook_SysGetRawForCurrStatic2),
                                         reinterpret_cast<void**>(&g_origSysGetRawForCurrStatic2),
                                         "LocalizationSystem::GetRawTextForCurrentLanguage(msg,lang)")) {
                        ++sysHooks;
                    }
                } else if (isStatic && pcount == 1 && !g_origSysGetRawForCurrStatic) {
                    if (CreateAndLogHook(target, reinterpret_cast<void*>(Hook_SysGetRawForCurrStatic),
                                         reinterpret_cast<void**>(&g_origSysGetRawForCurrStatic),
                                         "LocalizationSystem::GetRawTextForCurrentLanguage(1)")) {
                        ++sysHooks;
                    }
                } else if (!isStatic && pcount == 1 && !g_origSysGetRawForCurrInst) {
                    if (CreateAndLogHook(target, reinterpret_cast<void*>(Hook_SysGetRawForCurrInst),
                                         reinterpret_cast<void**>(&g_origSysGetRawForCurrInst),
                                         "LocalizationSystem::GetRawTextForCurrentLanguage(inst)")) {
                        ++sysHooks;
                    }
                }
            } else if (!isStatic && pcount == 1 && strcmp(mname, "FromLocalizedMessage") == 0 &&
                       !g_msgIsValueType &&
                       g_msgIdOffsetBoxed >= 0 && g_msgHiddenOffsetBoxed >= 0 && g_msgEnglishOffsetBoxed >= 0 &&
                       !g_origSysFromLocalizedMessage) {
                if (CheckMethodReturnFitsReg(m, "FromLocalizedMessage", locStrFitsReg)) {
                    void* target = GetMethodPointerChecked(m);
                    if (target && CreateAndLogHook(target, reinterpret_cast<void*>(Hook_SysFromLocalizedMessage),
                                                   reinterpret_cast<void**>(&g_origSysFromLocalizedMessage),
                                                   "LocalizationSystem::FromLocalizedMessage(msg)")) {
                        ++sysHooks;
                    }
                } else {
                    LogLineFlush("[Inspect] WARNING: Skipping FromLocalizedMessage hook (return type does not fit in RAX)");
                }
            } else if (!isStatic && pcount == 3 && strcmp(mname, "NodeToCommands_Translation") == 0 &&
                       !g_msgIsValueType && g_msgIdOffsetBoxed >= 0 && g_msgHiddenOffsetBoxed >= 0 &&
                       !g_origSysNodeToCommandsTranslation) {
                if (CheckMethodReturnFitsReg(m, "NodeToCommands_Translation", false)) {
                    void* target = GetMethodPointerChecked(m);
                    if (target && CreateAndLogHook(target, reinterpret_cast<void*>(Hook_SysNodeToCommandsTranslation),
                                                   reinterpret_cast<void**>(&g_origSysNodeToCommandsTranslation),
                                                   "LocalizationSystem::NodeToCommands_Translation")) {
                        ++sysHooks;
                    }
                } else {
                    LogLineFlush("[Inspect] WARNING: Skipping NodeToCommands_Translation hook (return type does not fit in RAX)");
                }
            }
        }
        LogLine("[Inspect] LocalizationSystem Get=%p get_ActiveLanguage=%p (static=%d)",
                g_sysGetPtr, g_getActiveLangRawPtr, g_getActiveLangIsStatic ? 1 : 0);
    }

    if (coreImg) {
        Il2CppClass* objCls = g_il2cpp.class_from_name(coreImg, "UnityEngine", "Object");
        if (objCls) {
            FieldInfo* cachedField = g_il2cpp.class_get_field_from_name(objCls, "m_CachedPtr");
            if (cachedField) {
                g_unityObjCachedPtrOffset = static_cast<int32_t>(g_il2cpp.field_get_offset(cachedField));
            }
            void* iter = nullptr;
            while (const MethodInfo* m = g_il2cpp.class_get_methods(objCls, &iter)) {
                const char* mname = g_il2cpp.method_get_name(m);
                uint32_t iflags = 0;
                bool isStatic = (g_il2cpp.method_get_flags(m, &iflags) & kMethodAttrStatic) != 0;
                if (mname && !isStatic && g_il2cpp.method_get_param_count(m) == 0 && strcmp(mname, "get_name") == 0) {
                    g_objGetNameMethod = m;
                    g_objGetNamePtr = reinterpret_cast<FnObjGetName>(GetMethodPointerChecked(m));
                    break;
                }
            }
            LogLine("[Inspect] UnityEngine.Object m_CachedPtr=%d get_name=%p",
                    g_unityObjCachedPtrOffset, g_objGetNamePtr);
        }
    }

    if (assetCls && g_unityObjCachedPtrOffset >= 0 && g_objGetNamePtr) {
        PatchSnapshot* initSnap = __atomic_load_n(&g_activeSnapshot, __ATOMIC_ACQUIRE);
        bool hasTextAssets = (initSnap && (!initSnap->zhCn.textAssets.Empty() || !initSnap->zhTw.textAssets.Empty()));

        if (hasTextAssets) {
            void* iter = nullptr;
            while (const MethodInfo* m = g_il2cpp.class_get_methods(assetCls, &iter)) {
                const char* mname = g_il2cpp.method_get_name(m);
                if (!mname || strcmp(mname, "GetText") != 0) {
                    continue;
                }
                uint32_t iflags = 0;
                bool isStatic = (g_il2cpp.method_get_flags(m, &iflags) & kMethodAttrStatic) != 0;
                uint32_t pcount = g_il2cpp.method_get_param_count(m);
                void* target = GetMethodPointerChecked(m);
                if (!target || isStatic) {
                    continue;
                }
                if (g_il2cpp.method_get_return_type) {
                    const Il2CppType* rt = g_il2cpp.method_get_return_type(m);
                    if (!rt || g_il2cpp.type_get_type(rt) != kIl2CppTypeString) {
                        continue;
                    }
                }
                if (pcount == 0 && !g_origTextAssetGetText0) {
                    if (CreateAndLogHook(target, reinterpret_cast<void*>(Hook_TextAssetGetText0),
                                         reinterpret_cast<void**>(&g_origTextAssetGetText0),
                                         "LocalizedTextAsset::GetText()")) {
                        ++assetHooks;
                    }
                } else if (pcount == 2 && !g_origTextAssetGetText2) {
                    const Il2CppType* p1 = g_il2cpp.method_get_param(m, 1);
                    if (p1 && g_il2cpp.type_get_type(p1) == kIl2CppTypeString) {
                        if (CreateAndLogHook(target, reinterpret_cast<void*>(Hook_TextAssetGetText2),
                                             reinterpret_cast<void**>(&g_origTextAssetGetText2),
                                             "LocalizedTextAsset::GetText(lang,str)")) {
                            ++assetHooks;
                        }
                    }
                }
            }
        }
    }

    if (tmpImg && g_unityObjCachedPtrOffset >= 0) {
        g_tmpTextClass = g_il2cpp.class_from_name(tmpImg, "TMPro", "TMP_Text");
        g_tmpUguiClass = g_il2cpp.class_from_name(tmpImg, "TMPro", "TextMeshProUGUI");
        if (g_tmpTextClass) {
            FieldInfo* mtextField = g_il2cpp.class_get_field_from_name(g_tmpTextClass, "m_text");
            if (mtextField) {
                g_tmpTextFieldOffset = static_cast<int32_t>(g_il2cpp.field_get_offset(mtextField));
            }
            LogLine("[Inspect] TMPro.TMP_Text=%p m_text=%d TMPro.TextMeshProUGUI=%p",
                    g_tmpTextClass, g_tmpTextFieldOffset, g_tmpUguiClass);

            if (g_tmpUguiClass && g_tmpTextFieldOffset >= 0) {
                void* iter = nullptr;
                while (const MethodInfo* m = g_il2cpp.class_get_methods(g_tmpTextClass, &iter)) {
                    const char* mname = g_il2cpp.method_get_name(m);
                    if (!mname || strcmp(mname, "set_text") != 0) {
                        continue;
                    }
                    uint32_t iflags = 0;
                    bool isStatic = (g_il2cpp.method_get_flags(m, &iflags) & kMethodAttrStatic) != 0;
                    if (isStatic || g_il2cpp.method_get_param_count(m) != 1 || g_origTmpSetText) {
                        continue;
                    }
                    const Il2CppType* p0 = g_il2cpp.method_get_param(m, 0);
                    if (!p0 || g_il2cpp.type_get_type(p0) != kIl2CppTypeString || !CheckMethodReturnIsVoid(m)) {
                        continue;
                    }
                    void* target = GetMethodPointerChecked(m);
                    if (target) {
                        g_tmpSetTextMethod = m;
                        if (CreateAndLogHook(target, reinterpret_cast<void*>(Hook_TmpSetText),
                                             reinterpret_cast<void**>(&g_origTmpSetText),
                                             "TMP_Text::set_text(string)")) {
                            ++tmpHooks;
                        }
                        break;
                    }
                }
            }
        }
        if (g_tmpUguiClass && g_tmpTextFieldOffset >= 0 && g_origTmpSetText) {
            Il2CppClass* curCls = g_tmpUguiClass;
            for (int depth = 0; curCls && depth < 12 && (!g_origTmpOnEnable || !g_origTmpOnDestroy); ++depth) {
                void* iter = nullptr;
                while (const MethodInfo* m = g_il2cpp.class_get_methods(curCls, &iter)) {
                    const char* mname = g_il2cpp.method_get_name(m);
                    if (!mname) {
                        continue;
                    }
                    uint32_t iflags = 0;
                    bool isStatic = (g_il2cpp.method_get_flags(m, &iflags) & kMethodAttrStatic) != 0;
                    if (isStatic || g_il2cpp.method_get_param_count(m) != 0) {
                        continue;
                    }
                    void* target = GetMethodPointerChecked(m);
                    if (!target) {
                        continue;
                    }
                    if (strcmp(mname, "OnEnable") == 0 && !g_origTmpOnEnable && CheckMethodReturnIsVoid(m)) {
                        if (CreateAndLogHook(target, reinterpret_cast<void*>(Hook_TmpOnEnable),
                                             reinterpret_cast<void**>(&g_origTmpOnEnable),
                                             "TextMeshProUGUI::OnEnable")) {
                            ++tmpHooks;
                        }
                    } else if (strcmp(mname, "OnDestroy") == 0 && !g_origTmpOnDestroy && CheckMethodReturnIsVoid(m)) {
                        if (CreateAndLogHook(target, reinterpret_cast<void*>(Hook_TmpOnDestroy),
                                             reinterpret_cast<void**>(&g_origTmpOnDestroy),
                                             "TextMeshProUGUI::OnDestroy")) {
                            ++tmpHooks;
                        }
                    }
                }
                curCls = g_il2cpp.class_get_parent(curCls);
            }
            if (!g_origTmpOnDestroy) {
                LogLineFlush("[Inspect] WARNING: TextMeshProUGUI::OnDestroy not found in inheritance chain; relying on weakrefs");
            }
        }
    }

    int hooksCreated = msgHooks + sysHooks + assetHooks + tmpHooks;
    LogLine("[Init] Hook summary: total=%d (msgHooks=%d, sysHooks=%d, assetHooks=%d, tmpHooks=%d)",
            hooksCreated, msgHooks, sysHooks, assetHooks, tmpHooks);

    if (!sysCls || (msgHooks == 0 && sysHooks == 0) || hooksCreated == 0) {
        LogLineFlush("[MinHook] WARNING: Core localization hooks missing (sysCls=%p, msg=%d, sys=%d, asset=%d, tmp=%d)! Dumping diagnostics:",
                     sysCls, msgHooks, sysHooks, assetHooks, tmpHooks);
        if (!sysCls) {
            LogLineFlush("[Init] HINT: Moon.Forsaken.LocalizationSystem not found - verify this is the Open Beta client (BuildID 36789+), not the older Early Access client (e.g. BuildID 29466).");
            EmitPatchStatusFailureOnce(
                "\u672A\u627E\u5230 Moon.Forsaken.LocalizationSystem\uFF08\u53EF\u80FD\u5B89\u88C5\u5230\u4E86\u65E7\u7248\u62A2\u5148\u4F53\u9A8C\u5BA2\u6237\u7AEF\uFF0C\u800C\u975E Steam Open Beta \u804C\u4E1A\u516C\u6D4B\u5206\u652F\uFF1Bmsg=%d sys=%d asset=%d tmp=%d\uFF09\u3002",
                msgHooks, sysHooks, assetHooks, tmpHooks);
        } else {
            EmitPatchStatusFailureOnce(
                "\u672C\u5730\u5316\u6838\u5FC3\u65B9\u6CD5\u6302\u94A9\u6570\u4E3A 0\uFF08msg=%d sys=%d asset=%d tmp=%d\uFF09\uFF0C\u5F53\u524D\u6E38\u620F\u7248\u672C\u53EF\u80FD\u4E0D\u517C\u5BB9\u3002",
                msgHooks, sysHooks, assetHooks, tmpHooks);
        }
        InspectAndLogClassMethods(msgCls, "LocalizedMessage");
        InspectAndLogClassMethods(sysCls, "LocalizationSystem");
        InspectAndLogClassMethods(assetCls, "LocalizedTextAsset");
        RestoreLoaderIatHooks();
        FlushLogFile();
        return;
    }

    MH_STATUS en = MH_EnableHook(MH_ALL_HOOKS);
    LogLineFlush("[MinHook] MH_EnableHook(MH_ALL_HOOKS) -> %d (hooks=%d)",
                 static_cast<int>(en), hooksCreated);
    if (en != MH_OK) {
        LogLineFlush("[MinHook] ERROR: MH_EnableHook failed (%d)", static_cast<int>(en));
        EmitPatchStatusFailureOnce("MinHook \u542F\u7528\u6302\u94A9\u5931\u8D25\uFF08error=%d\uFF09\u3002", static_cast<int>(en));
        RestoreLoaderIatHooks();
        return;
    }
    if (HMODULE up = GetModuleHandleW(L"UnityPlayer.dll")) {
        InstallUnityPlayerMessagePumpIatHooks(up);
    }
    RestoreLoaderIatHooks();

    if (viaFallback) {
        __atomic_fetch_or(
            &g_pendingRefresh,
            kPendingRefreshBindings | kPendingRefreshTmp | kPendingRefreshTmpRelookup,
            __ATOMIC_RELEASE);
        LogLine("[Init] Scheduled post-fallback full refresh (bindings + tracked TMP)");
    }
    __atomic_store_n(&g_il2cppInitReady, 1, __ATOMIC_RELEASE);

    PatchSnapshot* activeSnap = __atomic_load_n(&g_activeSnapshot, __ATOMIC_ACQUIRE);
    const char* dataVer = (activeSnap && !activeSnap->patchVersionUtf8.empty())
        ? activeSnap->patchVersionUtf8.c_str()
        : "?";
    const char* bidStr = g_detectedBuildIdUtf8[0] ? g_detectedBuildIdUtf8 : "unknown";
    if (InterlockedCompareExchange(&g_statusSummaryEmitted, 1, 0) == 0) {
        LogLineFlush(
            "\u3010\u6C49\u5316\u8865\u4E01\u72B6\u6001\uFF1A\u6B63\u5E38\u751F\u6548\u3011"
            "Proxy=%s Data=%s BuildID=%s "
            "\u7B80\u4E2D=%zu\u6761 \u7E41\u4E2D=%zu\u6761 "
            "Hooks(msg=%d, sys=%d, asset=%d, tmp=%d)\uFF0C"
            "\u6309 F8 \u53EF\u5B9E\u65F6\u5207\u6362\u5B98\u65B9\u539F\u7248/\u4F18\u5316\u7248\uFF0C"
            "F9 \u53EF\u70ED\u91CD\u8F7D\u8865\u4E01\u3002",
            kProxyVersion,
            dataVer,
            bidStr,
            activeSnap ? activeSnap->zhCn.totalEntries : 0,
            activeSnap ? activeSnap->zhTw.totalEntries : 0,
            msgHooks,
            sysHooks,
            assetHooks,
            tmpHooks);
    }
    LogLineFlush("[Init] Ready on main thread (path=%s). Press F8 to toggle vanilla/patched SC+TC, F9 to hot-reload JSON.",
                 viaFallback ? "msg-pump-fallback" : "fast-iat");
}

}  // namespace

extern "C" void NrfwPatchStart(HMODULE selfModule) {
    g_selfModule = selfModule;
    GetModulePeRange(selfModule, g_selfBase, g_selfEnd);

    g_state = new (std::nothrow) PatchRuntimeState();
    if (!g_state) {
        return;
    }
    InitializeCriticalSection(&g_state->hiddenMsgPatchCs);
    g_state->hiddenMsgPatchCsInit = true;

    g_patchReadyEvent = CreateEventW(nullptr, TRUE, FALSE, nullptr);
    g_prevExceptionFilter = SetUnhandledExceptionFilter(UnhandledCrashLogger);
    g_vehHandle = AddVectoredExceptionHandler(0, VectoredCrashLogger);
    InstallBootstrapIatHooks();

    g_loaderThread = CreateThread(nullptr, 0, JsonLoaderThread, nullptr, 0, nullptr);
    if (!g_loaderThread && g_patchReadyEvent) {
        SetEvent(g_patchReadyEvent);
    }
}

extern "C" void NrfwPatchStop(BOOL processTerminating) {
    InterlockedExchange(&g_stopRequested, 1);
    if (processTerminating) {
        // Under ExitProcess, skip locks, thread waits, MinHook teardown, and C++ dtors.
        return;
    }

    if (g_loaderThread) {
        WaitForSingleObject(g_loaderThread, 2000);
        CloseHandle(g_loaderThread);
        g_loaderThread = nullptr;
    }
    HANDLE rel = reinterpret_cast<HANDLE>(
        InterlockedExchangePointer(reinterpret_cast<PVOID volatile*>(&g_reloadThread), nullptr));
    if (rel) {
        WaitForSingleObject(rel, 2000);
        CloseHandle(rel);
    }

    if (g_gameHwnd && g_origWndProc && g_user32.get_window_long_ptr_w && g_user32.set_window_long_ptr_w) {
        if (g_user32.get_window_long_ptr_w(g_gameHwnd, GWLP_WNDPROC) == reinterpret_cast<LONG_PTR>(HookedWndProc)) {
            g_user32.set_window_long_ptr_w(
                g_gameHwnd, GWLP_WNDPROC, reinterpret_cast<LONG_PTR>(g_origWndProc));
        }
        g_origWndProc = nullptr;
        g_gameHwnd = nullptr;
    }

    RestoreAllIatHooks();

    if (InterlockedCompareExchange(&g_mhInitialized, 0, 0) != 0) {
        MH_DisableHook(MH_ALL_HOOKS);
        MH_Uninitialize();
        InterlockedExchange(&g_mhInitialized, 0);
    }

    if (g_vehHandle) {
        RemoveVectoredExceptionHandler(g_vehHandle);
        g_vehHandle = nullptr;
    }
    LPTOP_LEVEL_EXCEPTION_FILTER prevFilter = __atomic_exchange_n(&g_prevExceptionFilter, nullptr, __ATOMIC_ACQ_REL);
    SetUnhandledExceptionFilter(prevFilter);

    if (g_state) {
        __atomic_store_n(&g_activeSnapshot, nullptr, __ATOMIC_RELEASE);
        __atomic_store_n(&g_stagedSnapshot, nullptr, __ATOMIC_RELEASE);

        if (g_il2cpp.gchandle_free) {
            AcquireSRWLockExclusive(&g_tmpTrackLock);
            for (const auto& kv : g_state->trackedTmp) {
                if (kv.second.weakHandle) {
                    g_il2cpp.gchandle_free(kv.second.weakHandle);
                }
            }
            g_state->trackedTmp.clear();
            RebuildTrackedTmpBloomLocked();
            __atomic_store_n(&g_trackedTmpCount, 0, __ATOMIC_RELEASE);
            ReleaseSRWLockExclusive(&g_tmpTrackLock);
        }

        AcquireSRWLockExclusive(&g_snapshotListLock);
        for (PatchSnapshot* snap : g_state->allSnapshots) {
            if (snap) {
                if (g_il2cpp.gchandle_free) {
                    for (uintptr_t h : snap->cachedGcHandles) {
                        if (h) {
                            g_il2cpp.gchandle_free(h);
                        }
                    }
                }
                snap->cachedGcHandles.clear();
                delete snap;
            }
        }
        g_state->allSnapshots.clear();
        ReleaseSRWLockExclusive(&g_snapshotListLock);
    }

    AcquireSRWLockExclusive(&g_logLock);
    HANDLE hLog = __atomic_exchange_n(&g_logFile, INVALID_HANDLE_VALUE, __ATOMIC_ACQ_REL);
    if (hLog != INVALID_HANDLE_VALUE) {
        FlushFileBuffers(hLog);
        CloseHandle(hLog);
    }
    ReleaseSRWLockExclusive(&g_logLock);

    if (g_patchReadyEvent) {
        CloseHandle(g_patchReadyEvent);
        g_patchReadyEvent = nullptr;
    }

    if (g_state) {
        if (g_state->hiddenMsgPatchCsInit) {
            DeleteCriticalSection(&g_state->hiddenMsgPatchCs);
            g_state->hiddenMsgPatchCsInit = false;
        }
        delete g_state;
        g_state = nullptr;
    }
}
