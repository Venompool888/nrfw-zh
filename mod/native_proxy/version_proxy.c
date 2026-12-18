#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <stdint.h>

#ifndef LOAD_LIBRARY_SEARCH_SYSTEM32
#define LOAD_LIBRARY_SEARCH_SYSTEM32 0x00000800
#endif

#ifndef VFF_BUFFTOOSMALL
#define VFF_BUFFTOOSMALL 0x0004
#endif

#ifndef VIF_OUTOFMEMORY
#define VIF_OUTOFMEMORY 0x00008000L
#endif

#ifdef __cplusplus
extern "C" {
#endif
void NrfwPatchStart(HMODULE selfModule);
void NrfwPatchStop(BOOL processTerminating);
#ifdef __cplusplus
}
#endif

typedef BOOL(WINAPI* PFN_GetFileVersionInfoA)(LPCSTR, DWORD, DWORD, LPVOID);
typedef BOOL(WINAPI* PFN_GetFileVersionInfoByHandle)(DWORD, HANDLE, LPVOID*, PDWORD);
typedef BOOL(WINAPI* PFN_GetFileVersionInfoExA)(DWORD, LPCSTR, DWORD, DWORD, LPVOID);
typedef BOOL(WINAPI* PFN_GetFileVersionInfoExW)(DWORD, LPCWSTR, DWORD, DWORD, LPVOID);
typedef DWORD(WINAPI* PFN_GetFileVersionInfoSizeA)(LPCSTR, LPDWORD);
typedef DWORD(WINAPI* PFN_GetFileVersionInfoSizeExA)(DWORD, LPCSTR, LPDWORD);
typedef DWORD(WINAPI* PFN_GetFileVersionInfoSizeExW)(DWORD, LPCWSTR, LPDWORD);
typedef DWORD(WINAPI* PFN_GetFileVersionInfoSizeW)(LPCWSTR, LPDWORD);
typedef BOOL(WINAPI* PFN_GetFileVersionInfoW)(LPCWSTR, DWORD, DWORD, LPVOID);
typedef DWORD(WINAPI* PFN_VerFindFileA)(DWORD, LPSTR, LPSTR, LPSTR, LPSTR, PUINT, LPSTR, PUINT);
typedef DWORD(WINAPI* PFN_VerFindFileW)(DWORD, LPWSTR, LPWSTR, LPWSTR, LPWSTR, PUINT, LPWSTR, PUINT);
typedef DWORD(WINAPI* PFN_VerInstallFileA)(DWORD, LPSTR, LPSTR, LPSTR, LPSTR, LPSTR, LPSTR, PUINT);
typedef DWORD(WINAPI* PFN_VerInstallFileW)(DWORD, LPWSTR, LPWSTR, LPWSTR, LPWSTR, LPWSTR, LPWSTR, PUINT);
typedef BOOL(WINAPI* PFN_VerQueryValueA)(LPCVOID, LPCSTR, LPVOID*, PUINT);
typedef BOOL(WINAPI* PFN_VerQueryValueW)(LPCVOID, LPCWSTR, LPVOID*, PUINT);

static HMODULE g_selfModule = NULL;
static uintptr_t g_selfBase = 0;
static uintptr_t g_selfEnd = 0;
static volatile LONG g_isGameProcess = 0;
static HMODULE g_kernelBaseDll = NULL;
static HMODULE g_realVersionDll = NULL;

static PVOID volatile pfn_GetFileVersionInfoA = NULL;
static PVOID volatile pfn_GetFileVersionInfoByHandle = NULL;
static PVOID volatile pfn_GetFileVersionInfoExA = NULL;
static PVOID volatile pfn_GetFileVersionInfoExW = NULL;
static PVOID volatile pfn_GetFileVersionInfoSizeA = NULL;
static PVOID volatile pfn_GetFileVersionInfoSizeExA = NULL;
static PVOID volatile pfn_GetFileVersionInfoSizeExW = NULL;
static PVOID volatile pfn_GetFileVersionInfoSizeW = NULL;
static PVOID volatile pfn_GetFileVersionInfoW = NULL;
static PVOID volatile pfn_VerFindFileA = NULL;
static PVOID volatile pfn_VerFindFileW = NULL;
static PVOID volatile pfn_VerInstallFileA = NULL;
static PVOID volatile pfn_VerInstallFileW = NULL;
static PVOID volatile pfn_VerQueryValueA = NULL;
static PVOID volatile pfn_VerQueryValueW = NULL;

static void InitSelfImageRange(HMODULE mod) {
    if (!mod) {
        return;
    }
    const uint8_t* base = (const uint8_t*)mod;
    const IMAGE_DOS_HEADER* dos = (const IMAGE_DOS_HEADER*)base;
    if (dos->e_magic != IMAGE_DOS_SIGNATURE || dos->e_lfanew <= 0 || dos->e_lfanew > 0x10000) {
        return;
    }
    const IMAGE_NT_HEADERS64* nt = (const IMAGE_NT_HEADERS64*)(base + dos->e_lfanew);
    if (nt->Signature != IMAGE_NT_SIGNATURE ||
        nt->OptionalHeader.Magic != IMAGE_NT_OPTIONAL_HDR64_MAGIC) {
        return;
    }
    g_selfBase = (uintptr_t)mod;
    g_selfEnd = g_selfBase + (uintptr_t)nt->OptionalHeader.SizeOfImage;
}

static BOOL IsAddressInSelf(PVOID p) {
    uintptr_t addr = (uintptr_t)p;
    return g_selfBase != 0 && addr >= g_selfBase && addr < g_selfEnd;
}

static HMODULE LoadSystemVersionDll(void) {
    HMODULE existing = (HMODULE)__atomic_load_n(&g_realVersionDll, __ATOMIC_ACQUIRE);
    if (existing) {
        return existing;
    }

    UINT needed = GetSystemDirectoryW(NULL, 0);
    if (needed == 0) {
        return NULL;
    }

    WCHAR stackBuf[260];
    WCHAR* heapBuf = NULL;
    SIZE_T bufChars = (SIZE_T)needed + 16u;
    WCHAR* sysPath = stackBuf;
    if (bufChars > (SIZE_T)(sizeof(stackBuf) / sizeof(stackBuf[0]))) {
        heapBuf = (WCHAR*)HeapAlloc(GetProcessHeap(), 0, bufChars * sizeof(WCHAR));
        if (!heapBuf) {
            return NULL;
        }
        sysPath = heapBuf;
    }

    HMODULE loaded = NULL;
    UINT len = GetSystemDirectoryW(sysPath, (UINT)bufChars);
    if (len > 0 && len < bufChars - 13u) {
        const WCHAR* suffix = (sysPath[len - 1] == L'\\' || sysPath[len - 1] == L'/')
            ? L"version.dll"
            : L"\\version.dll";
        SIZE_T i = 0;
        while (suffix[i] != L'\0') {
            sysPath[len + i] = suffix[i];
            ++i;
        }
        sysPath[len + i] = L'\0';

        loaded = LoadLibraryExW(sysPath, NULL, LOAD_LIBRARY_SEARCH_SYSTEM32);
        if (!loaded) {
            loaded = LoadLibraryW(sysPath);
        }
    }

    if (heapBuf) {
        HeapFree(GetProcessHeap(), 0, heapBuf);
    }

    if (!loaded) {
        return NULL;
    }
    if (loaded == g_selfModule) {
        FreeLibrary(loaded);
        return NULL;
    }

    PVOID prev = InterlockedCompareExchangePointer((PVOID volatile*)&g_realVersionDll, (PVOID)loaded, NULL);
    if (prev != NULL) {
        FreeLibrary(loaded);
        return (HMODULE)prev;
    }
    return loaded;
}

static PVOID ResolveProxyProc(PVOID volatile* slot, const char* procName, BOOL allowKernelBase) {
    PVOID fn = __atomic_load_n(slot, __ATOMIC_ACQUIRE);
    if (fn) {
        return fn;
    }

    if (allowKernelBase) {
        HMODULE kb = (HMODULE)__atomic_load_n(&g_kernelBaseDll, __ATOMIC_ACQUIRE);
        if (!kb) {
            kb = GetModuleHandleW(L"kernelbase.dll");
            if (kb) {
                PVOID prevKb = InterlockedCompareExchangePointer((PVOID volatile*)&g_kernelBaseDll, (PVOID)kb, NULL);
                if (prevKb) {
                    kb = (HMODULE)prevKb;
                }
            }
        }
        if (kb) {
            FARPROC p = GetProcAddress(kb, procName);
            if (p && !IsAddressInSelf((PVOID)p)) {
                PVOID prev = InterlockedCompareExchangePointer(slot, (PVOID)p, NULL);
                return prev ? prev : (PVOID)p;
            }
        }
    }

    HMODULE rv = LoadSystemVersionDll();
    if (rv) {
        FARPROC p = GetProcAddress(rv, procName);
        if (p && !IsAddressInSelf((PVOID)p)) {
            PVOID prev = InterlockedCompareExchangePointer(slot, (PVOID)p, NULL);
            return prev ? prev : (PVOID)p;
        }
    }
    return NULL;
}

static BOOL IsTargetGameProcess(void) {
    WCHAR stackBuf[512];
    WCHAR* buf = stackBuf;
    WCHAR* heapBuf = NULL;
    DWORD cap = (DWORD)(sizeof(stackBuf) / sizeof(stackBuf[0]));
    DWORD len = 0;

    for (;;) {
        SetLastError(0);
        len = GetModuleFileNameW(NULL, buf, cap);
        if (len == 0) {
            if (heapBuf) {
                HeapFree(GetProcessHeap(), 0, heapBuf);
            }
            return FALSE;
        }
        if (len < cap && GetLastError() != ERROR_INSUFFICIENT_BUFFER) {
            break;
        }
        if (cap >= 32768u) {
            if (heapBuf) {
                HeapFree(GetProcessHeap(), 0, heapBuf);
            }
            return FALSE;
        }
        DWORD nextCap = cap * 2u;
        if (nextCap > 32768u) {
            nextCap = 32768u;
        }
        WCHAR* nextBuf = (WCHAR*)HeapAlloc(GetProcessHeap(), 0, (SIZE_T)nextCap * sizeof(WCHAR));
        if (!nextBuf) {
            if (heapBuf) {
                HeapFree(GetProcessHeap(), 0, heapBuf);
            }
            return FALSE;
        }
        if (heapBuf) {
            HeapFree(GetProcessHeap(), 0, heapBuf);
        }
        heapBuf = nextBuf;
        buf = heapBuf;
        cap = nextCap;
    }

    const WCHAR* base = buf;
    for (DWORD i = len; i > 0; --i) {
        WCHAR ch = buf[i - 1];
        if (ch == L'\\' || ch == L'/') {
            base = buf + i;
            break;
        }
    }

    BOOL matched = (CompareStringOrdinal(base, -1, L"NoRestForTheWicked.exe", -1, TRUE) == CSTR_EQUAL);
    if (heapBuf) {
        HeapFree(GetProcessHeap(), 0, heapBuf);
    }
    return matched;
}

BOOL WINAPI GetFileVersionInfoA(LPCSTR lptstrFilename, DWORD dwHandle, DWORD dwLen, LPVOID lpData) {
    PFN_GetFileVersionInfoA fn = (PFN_GetFileVersionInfoA)ResolveProxyProc(&pfn_GetFileVersionInfoA, "GetFileVersionInfoA", TRUE);
    if (!fn) {
        SetLastError(ERROR_PROC_NOT_FOUND);
        return FALSE;
    }
    return fn(lptstrFilename, dwHandle, dwLen, lpData);
}

BOOL WINAPI GetFileVersionInfoByHandle(DWORD dwFlags, HANDLE hFile, LPVOID* lplpData, PDWORD pdwLen) {
    PFN_GetFileVersionInfoByHandle fn = (PFN_GetFileVersionInfoByHandle)ResolveProxyProc(&pfn_GetFileVersionInfoByHandle, "GetFileVersionInfoByHandle", TRUE);
    if (!fn) {
        SetLastError(ERROR_PROC_NOT_FOUND);
        return FALSE;
    }
    return fn(dwFlags, hFile, lplpData, pdwLen);
}

BOOL WINAPI GetFileVersionInfoExA(DWORD dwFlags, LPCSTR lpwstrFilename, DWORD dwHandle, DWORD dwLen, LPVOID lpData) {
    PFN_GetFileVersionInfoExA fn = (PFN_GetFileVersionInfoExA)ResolveProxyProc(&pfn_GetFileVersionInfoExA, "GetFileVersionInfoExA", TRUE);
    if (!fn) {
        SetLastError(ERROR_PROC_NOT_FOUND);
        return FALSE;
    }
    return fn(dwFlags, lpwstrFilename, dwHandle, dwLen, lpData);
}

BOOL WINAPI GetFileVersionInfoExW(DWORD dwFlags, LPCWSTR lpwstrFilename, DWORD dwHandle, DWORD dwLen, LPVOID lpData) {
    PFN_GetFileVersionInfoExW fn = (PFN_GetFileVersionInfoExW)ResolveProxyProc(&pfn_GetFileVersionInfoExW, "GetFileVersionInfoExW", TRUE);
    if (!fn) {
        SetLastError(ERROR_PROC_NOT_FOUND);
        return FALSE;
    }
    return fn(dwFlags, lpwstrFilename, dwHandle, dwLen, lpData);
}

DWORD WINAPI GetFileVersionInfoSizeA(LPCSTR lptstrFilename, LPDWORD lpdwHandle) {
    PFN_GetFileVersionInfoSizeA fn = (PFN_GetFileVersionInfoSizeA)ResolveProxyProc(&pfn_GetFileVersionInfoSizeA, "GetFileVersionInfoSizeA", TRUE);
    if (!fn) {
        if (lpdwHandle) {
            *lpdwHandle = 0;
        }
        SetLastError(ERROR_PROC_NOT_FOUND);
        return 0;
    }
    return fn(lptstrFilename, lpdwHandle);
}

DWORD WINAPI GetFileVersionInfoSizeExA(DWORD dwFlags, LPCSTR lpwstrFilename, LPDWORD lpdwHandle) {
    PFN_GetFileVersionInfoSizeExA fn = (PFN_GetFileVersionInfoSizeExA)ResolveProxyProc(&pfn_GetFileVersionInfoSizeExA, "GetFileVersionInfoSizeExA", TRUE);
    if (!fn) {
        if (lpdwHandle) {
            *lpdwHandle = 0;
        }
        SetLastError(ERROR_PROC_NOT_FOUND);
        return 0;
    }
    return fn(dwFlags, lpwstrFilename, lpdwHandle);
}

DWORD WINAPI GetFileVersionInfoSizeExW(DWORD dwFlags, LPCWSTR lpwstrFilename, LPDWORD lpdwHandle) {
    PFN_GetFileVersionInfoSizeExW fn = (PFN_GetFileVersionInfoSizeExW)ResolveProxyProc(&pfn_GetFileVersionInfoSizeExW, "GetFileVersionInfoSizeExW", TRUE);
    if (!fn) {
        if (lpdwHandle) {
            *lpdwHandle = 0;
        }
        SetLastError(ERROR_PROC_NOT_FOUND);
        return 0;
    }
    return fn(dwFlags, lpwstrFilename, lpdwHandle);
}

DWORD WINAPI GetFileVersionInfoSizeW(LPCWSTR lptstrFilename, LPDWORD lpdwHandle) {
    PFN_GetFileVersionInfoSizeW fn = (PFN_GetFileVersionInfoSizeW)ResolveProxyProc(&pfn_GetFileVersionInfoSizeW, "GetFileVersionInfoSizeW", TRUE);
    if (!fn) {
        if (lpdwHandle) {
            *lpdwHandle = 0;
        }
        SetLastError(ERROR_PROC_NOT_FOUND);
        return 0;
    }
    return fn(lptstrFilename, lpdwHandle);
}

BOOL WINAPI GetFileVersionInfoW(LPCWSTR lptstrFilename, DWORD dwHandle, DWORD dwLen, LPVOID lpData) {
    PFN_GetFileVersionInfoW fn = (PFN_GetFileVersionInfoW)ResolveProxyProc(&pfn_GetFileVersionInfoW, "GetFileVersionInfoW", TRUE);
    if (!fn) {
        SetLastError(ERROR_PROC_NOT_FOUND);
        return FALSE;
    }
    return fn(lptstrFilename, dwHandle, dwLen, lpData);
}

DWORD WINAPI VerFindFileA(DWORD uFlags, LPSTR szFileName, LPSTR szWinDir, LPSTR szAppDir, LPSTR szCurDir, PUINT puCurDirLen, LPSTR szDestDir, PUINT puDestDirLen) {
    PFN_VerFindFileA fn = (PFN_VerFindFileA)ResolveProxyProc(&pfn_VerFindFileA, "VerFindFileA", TRUE);
    if (!fn) {
        SetLastError(ERROR_PROC_NOT_FOUND);
        return VFF_BUFFTOOSMALL;
    }
    return fn(uFlags, szFileName, szWinDir, szAppDir, szCurDir, puCurDirLen, szDestDir, puDestDirLen);
}

DWORD WINAPI VerFindFileW(DWORD uFlags, LPWSTR szFileName, LPWSTR szWinDir, LPWSTR szAppDir, LPWSTR szCurDir, PUINT puCurDirLen, LPWSTR szDestDir, PUINT puDestDirLen) {
    PFN_VerFindFileW fn = (PFN_VerFindFileW)ResolveProxyProc(&pfn_VerFindFileW, "VerFindFileW", TRUE);
    if (!fn) {
        SetLastError(ERROR_PROC_NOT_FOUND);
        return VFF_BUFFTOOSMALL;
    }
    return fn(uFlags, szFileName, szWinDir, szAppDir, szCurDir, puCurDirLen, szDestDir, puDestDirLen);
}

DWORD WINAPI VerInstallFileA(DWORD uFlags, LPSTR szSrcFileName, LPSTR szDestFileName, LPSTR szSrcDir, LPSTR szDestDir, LPSTR szCurDir, LPSTR szTmpFile, PUINT puTmpFileLen) {
    PFN_VerInstallFileA fn = (PFN_VerInstallFileA)ResolveProxyProc(&pfn_VerInstallFileA, "VerInstallFileA", FALSE);
    if (!fn) {
        SetLastError(ERROR_PROC_NOT_FOUND);
        return (DWORD)VIF_OUTOFMEMORY;
    }
    return fn(uFlags, szSrcFileName, szDestFileName, szSrcDir, szDestDir, szCurDir, szTmpFile, puTmpFileLen);
}

DWORD WINAPI VerInstallFileW(DWORD uFlags, LPWSTR szSrcFileName, LPWSTR szDestFileName, LPWSTR szSrcDir, LPWSTR szDestDir, LPWSTR szCurDir, LPWSTR szTmpFile, PUINT puTmpFileLen) {
    PFN_VerInstallFileW fn = (PFN_VerInstallFileW)ResolveProxyProc(&pfn_VerInstallFileW, "VerInstallFileW", FALSE);
    if (!fn) {
        SetLastError(ERROR_PROC_NOT_FOUND);
        return (DWORD)VIF_OUTOFMEMORY;
    }
    return fn(uFlags, szSrcFileName, szDestFileName, szSrcDir, szDestDir, szCurDir, szTmpFile, puTmpFileLen);
}

BOOL WINAPI VerQueryValueA(LPCVOID pBlock, LPCSTR lpSubBlock, LPVOID* lplpBuffer, PUINT puLen) {
    PFN_VerQueryValueA fn = (PFN_VerQueryValueA)ResolveProxyProc(&pfn_VerQueryValueA, "VerQueryValueA", TRUE);
    if (!fn) {
        SetLastError(ERROR_PROC_NOT_FOUND);
        return FALSE;
    }
    return fn(pBlock, lpSubBlock, lplpBuffer, puLen);
}

BOOL WINAPI VerQueryValueW(LPCVOID pBlock, LPCWSTR lpSubBlock, LPVOID* lplpBuffer, PUINT puLen) {
    PFN_VerQueryValueW fn = (PFN_VerQueryValueW)ResolveProxyProc(&pfn_VerQueryValueW, "VerQueryValueW", TRUE);
    if (!fn) {
        SetLastError(ERROR_PROC_NOT_FOUND);
        return FALSE;
    }
    return fn(pBlock, lpSubBlock, lplpBuffer, puLen);
}

BOOL WINAPI DllMain(HINSTANCE hinstDLL, DWORD fdwReason, LPVOID lpvReserved) {
    if (fdwReason == DLL_PROCESS_ATTACH) {
        g_selfModule = hinstDLL;
        InitSelfImageRange(hinstDLL);
        DisableThreadLibraryCalls(hinstDLL);
        if (IsTargetGameProcess()) {
            InterlockedExchange(&g_isGameProcess, 1);
            NrfwPatchStart(hinstDLL);
        }
    } else if (fdwReason == DLL_PROCESS_DETACH) {
        if (InterlockedCompareExchange(&g_isGameProcess, 0, 0) != 0) {
            NrfwPatchStop(lpvReserved != NULL);
        }
    }
    return TRUE;
}
