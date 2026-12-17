#define WIN32_LEAN_AND_MEAN
#include <windows.h>

#ifdef __cplusplus
extern "C" {
#endif
void NrfwPatchStart(HMODULE selfModule);
void NrfwPatchStop(void);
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
typedef DWORD(WINAPI* PFN_VerLanguageNameA)(DWORD, LPSTR, DWORD);
typedef DWORD(WINAPI* PFN_VerLanguageNameW)(DWORD, LPWSTR, DWORD);
typedef BOOL(WINAPI* PFN_VerQueryValueA)(LPCVOID, LPCSTR, LPVOID*, PUINT);
typedef BOOL(WINAPI* PFN_VerQueryValueW)(LPCVOID, LPCWSTR, LPVOID*, PUINT);

static INIT_ONCE g_initOnce = INIT_ONCE_STATIC_INIT;
static HMODULE g_realVersionDll = NULL;

static PFN_GetFileVersionInfoA pfn_GetFileVersionInfoA = NULL;
static PFN_GetFileVersionInfoByHandle pfn_GetFileVersionInfoByHandle = NULL;
static PFN_GetFileVersionInfoExA pfn_GetFileVersionInfoExA = NULL;
static PFN_GetFileVersionInfoExW pfn_GetFileVersionInfoExW = NULL;
static PFN_GetFileVersionInfoSizeA pfn_GetFileVersionInfoSizeA = NULL;
static PFN_GetFileVersionInfoSizeExA pfn_GetFileVersionInfoSizeExA = NULL;
static PFN_GetFileVersionInfoSizeExW pfn_GetFileVersionInfoSizeExW = NULL;
static PFN_GetFileVersionInfoSizeW pfn_GetFileVersionInfoSizeW = NULL;
static PFN_GetFileVersionInfoW pfn_GetFileVersionInfoW = NULL;
static PFN_VerFindFileA pfn_VerFindFileA = NULL;
static PFN_VerFindFileW pfn_VerFindFileW = NULL;
static PFN_VerInstallFileA pfn_VerInstallFileA = NULL;
static PFN_VerInstallFileW pfn_VerInstallFileW = NULL;
static PFN_VerLanguageNameA pfn_VerLanguageNameA = NULL;
static PFN_VerLanguageNameW pfn_VerLanguageNameW = NULL;
static PFN_VerQueryValueA pfn_VerQueryValueA = NULL;
static PFN_VerQueryValueW pfn_VerQueryValueW = NULL;

static BOOL CALLBACK InitRealVersionDllCallback(PINIT_ONCE initOnce, PVOID param, PVOID* context) {
    (void)initOnce;
    (void)param;
    (void)context;

    WCHAR sysDir[MAX_PATH];
    UINT len = GetSystemDirectoryW(sysDir, MAX_PATH);
    if (len == 0 || len >= MAX_PATH - 16) {
        return FALSE;
    }

    const WCHAR suffix[] = L"\\version.dll";
    for (UINT i = 0; i < (UINT)(sizeof(suffix) / sizeof(suffix[0])); ++i) {
        sysDir[len + i] = suffix[i];
    }

    g_realVersionDll = LoadLibraryW(sysDir);
    if (!g_realVersionDll) {
        return FALSE;
    }

    pfn_GetFileVersionInfoA = (PFN_GetFileVersionInfoA)(void*)GetProcAddress(g_realVersionDll, "GetFileVersionInfoA");
    pfn_GetFileVersionInfoByHandle = (PFN_GetFileVersionInfoByHandle)(void*)GetProcAddress(g_realVersionDll, "GetFileVersionInfoByHandle");
    pfn_GetFileVersionInfoExA = (PFN_GetFileVersionInfoExA)(void*)GetProcAddress(g_realVersionDll, "GetFileVersionInfoExA");
    pfn_GetFileVersionInfoExW = (PFN_GetFileVersionInfoExW)(void*)GetProcAddress(g_realVersionDll, "GetFileVersionInfoExW");
    pfn_GetFileVersionInfoSizeA = (PFN_GetFileVersionInfoSizeA)(void*)GetProcAddress(g_realVersionDll, "GetFileVersionInfoSizeA");
    pfn_GetFileVersionInfoSizeExA = (PFN_GetFileVersionInfoSizeExA)(void*)GetProcAddress(g_realVersionDll, "GetFileVersionInfoSizeExA");
    pfn_GetFileVersionInfoSizeExW = (PFN_GetFileVersionInfoSizeExW)(void*)GetProcAddress(g_realVersionDll, "GetFileVersionInfoSizeExW");
    pfn_GetFileVersionInfoSizeW = (PFN_GetFileVersionInfoSizeW)(void*)GetProcAddress(g_realVersionDll, "GetFileVersionInfoSizeW");
    pfn_GetFileVersionInfoW = (PFN_GetFileVersionInfoW)(void*)GetProcAddress(g_realVersionDll, "GetFileVersionInfoW");
    pfn_VerFindFileA = (PFN_VerFindFileA)(void*)GetProcAddress(g_realVersionDll, "VerFindFileA");
    pfn_VerFindFileW = (PFN_VerFindFileW)(void*)GetProcAddress(g_realVersionDll, "VerFindFileW");
    pfn_VerInstallFileA = (PFN_VerInstallFileA)(void*)GetProcAddress(g_realVersionDll, "VerInstallFileA");
    pfn_VerInstallFileW = (PFN_VerInstallFileW)(void*)GetProcAddress(g_realVersionDll, "VerInstallFileW");
    pfn_VerLanguageNameA = (PFN_VerLanguageNameA)(void*)GetProcAddress(g_realVersionDll, "VerLanguageNameA");
    pfn_VerLanguageNameW = (PFN_VerLanguageNameW)(void*)GetProcAddress(g_realVersionDll, "VerLanguageNameW");
    pfn_VerQueryValueA = (PFN_VerQueryValueA)(void*)GetProcAddress(g_realVersionDll, "VerQueryValueA");
    pfn_VerQueryValueW = (PFN_VerQueryValueW)(void*)GetProcAddress(g_realVersionDll, "VerQueryValueW");
    return TRUE;
}

static void EnsureRealVersionDll(void) {
    InitOnceExecuteOnce(&g_initOnce, InitRealVersionDllCallback, NULL, NULL);
}

BOOL WINAPI GetFileVersionInfoA(LPCSTR lptstrFilename, DWORD dwHandle, DWORD dwLen, LPVOID lpData) {
    EnsureRealVersionDll();
    return pfn_GetFileVersionInfoA ? pfn_GetFileVersionInfoA(lptstrFilename, dwHandle, dwLen, lpData) : FALSE;
}

BOOL WINAPI GetFileVersionInfoByHandle(DWORD dwFlags, HANDLE hFile, LPVOID* lplpData, PDWORD pdwLen) {
    EnsureRealVersionDll();
    return pfn_GetFileVersionInfoByHandle ? pfn_GetFileVersionInfoByHandle(dwFlags, hFile, lplpData, pdwLen) : FALSE;
}

BOOL WINAPI GetFileVersionInfoExA(DWORD dwFlags, LPCSTR lpwstrFilename, DWORD dwHandle, DWORD dwLen, LPVOID lpData) {
    EnsureRealVersionDll();
    return pfn_GetFileVersionInfoExA ? pfn_GetFileVersionInfoExA(dwFlags, lpwstrFilename, dwHandle, dwLen, lpData) : FALSE;
}

BOOL WINAPI GetFileVersionInfoExW(DWORD dwFlags, LPCWSTR lpwstrFilename, DWORD dwHandle, DWORD dwLen, LPVOID lpData) {
    EnsureRealVersionDll();
    return pfn_GetFileVersionInfoExW ? pfn_GetFileVersionInfoExW(dwFlags, lpwstrFilename, dwHandle, dwLen, lpData) : FALSE;
}

DWORD WINAPI GetFileVersionInfoSizeA(LPCSTR lptstrFilename, LPDWORD lpdwHandle) {
    EnsureRealVersionDll();
    return pfn_GetFileVersionInfoSizeA ? pfn_GetFileVersionInfoSizeA(lptstrFilename, lpdwHandle) : 0;
}

DWORD WINAPI GetFileVersionInfoSizeExA(DWORD dwFlags, LPCSTR lpwstrFilename, LPDWORD lpdwHandle) {
    EnsureRealVersionDll();
    return pfn_GetFileVersionInfoSizeExA ? pfn_GetFileVersionInfoSizeExA(dwFlags, lpwstrFilename, lpdwHandle) : 0;
}

DWORD WINAPI GetFileVersionInfoSizeExW(DWORD dwFlags, LPCWSTR lpwstrFilename, LPDWORD lpdwHandle) {
    EnsureRealVersionDll();
    return pfn_GetFileVersionInfoSizeExW ? pfn_GetFileVersionInfoSizeExW(dwFlags, lpwstrFilename, lpdwHandle) : 0;
}

DWORD WINAPI GetFileVersionInfoSizeW(LPCWSTR lptstrFilename, LPDWORD lpdwHandle) {
    EnsureRealVersionDll();
    return pfn_GetFileVersionInfoSizeW ? pfn_GetFileVersionInfoSizeW(lptstrFilename, lpdwHandle) : 0;
}

BOOL WINAPI GetFileVersionInfoW(LPCWSTR lptstrFilename, DWORD dwHandle, DWORD dwLen, LPVOID lpData) {
    EnsureRealVersionDll();
    return pfn_GetFileVersionInfoW ? pfn_GetFileVersionInfoW(lptstrFilename, dwHandle, dwLen, lpData) : FALSE;
}

DWORD WINAPI VerFindFileA(DWORD uFlags, LPSTR szFileName, LPSTR szWinDir, LPSTR szAppDir, LPSTR szCurDir, PUINT puCurDirLen, LPSTR szDestDir, PUINT puDestDirLen) {
    EnsureRealVersionDll();
    return pfn_VerFindFileA ? pfn_VerFindFileA(uFlags, szFileName, szWinDir, szAppDir, szCurDir, puCurDirLen, szDestDir, puDestDirLen) : 0;
}

DWORD WINAPI VerFindFileW(DWORD uFlags, LPWSTR szFileName, LPWSTR szWinDir, LPWSTR szAppDir, LPWSTR szCurDir, PUINT puCurDirLen, LPWSTR szDestDir, PUINT puDestDirLen) {
    EnsureRealVersionDll();
    return pfn_VerFindFileW ? pfn_VerFindFileW(uFlags, szFileName, szWinDir, szAppDir, szCurDir, puCurDirLen, szDestDir, puDestDirLen) : 0;
}

DWORD WINAPI VerInstallFileA(DWORD uFlags, LPSTR szSrcFileName, LPSTR szDestFileName, LPSTR szSrcDir, LPSTR szDestDir, LPSTR szCurDir, LPSTR szTmpFile, PUINT puTmpFileLen) {
    EnsureRealVersionDll();
    return pfn_VerInstallFileA ? pfn_VerInstallFileA(uFlags, szSrcFileName, szDestFileName, szSrcDir, szDestDir, szCurDir, szTmpFile, puTmpFileLen) : 0;
}

DWORD WINAPI VerInstallFileW(DWORD uFlags, LPWSTR szSrcFileName, LPWSTR szDestFileName, LPWSTR szSrcDir, LPWSTR szDestDir, LPWSTR szCurDir, LPWSTR szTmpFile, PUINT puTmpFileLen) {
    EnsureRealVersionDll();
    return pfn_VerInstallFileW ? pfn_VerInstallFileW(uFlags, szSrcFileName, szDestFileName, szSrcDir, szDestDir, szCurDir, szTmpFile, puTmpFileLen) : 0;
}

DWORD WINAPI VerLanguageNameA(DWORD wLang, LPSTR szLang, DWORD cchLang) {
    EnsureRealVersionDll();
    return pfn_VerLanguageNameA ? pfn_VerLanguageNameA(wLang, szLang, cchLang) : 0;
}

DWORD WINAPI VerLanguageNameW(DWORD wLang, LPWSTR szLang, DWORD cchLang) {
    EnsureRealVersionDll();
    return pfn_VerLanguageNameW ? pfn_VerLanguageNameW(wLang, szLang, cchLang) : 0;
}

BOOL WINAPI VerQueryValueA(LPCVOID pBlock, LPCSTR lpSubBlock, LPVOID* lplpBuffer, PUINT puLen) {
    EnsureRealVersionDll();
    return pfn_VerQueryValueA ? pfn_VerQueryValueA(pBlock, lpSubBlock, lplpBuffer, puLen) : FALSE;
}

BOOL WINAPI VerQueryValueW(LPCVOID pBlock, LPCWSTR lpSubBlock, LPVOID* lplpBuffer, PUINT puLen) {
    EnsureRealVersionDll();
    return pfn_VerQueryValueW ? pfn_VerQueryValueW(pBlock, lpSubBlock, lplpBuffer, puLen) : FALSE;
}

BOOL WINAPI DllMain(HINSTANCE hinstDLL, DWORD fdwReason, LPVOID lpvReserved) {
    if (fdwReason == DLL_PROCESS_ATTACH) {
        DisableThreadLibraryCalls(hinstDLL);
        NrfwPatchStart(hinstDLL);
    } else if (fdwReason == DLL_PROCESS_DETACH) {
        if (lpvReserved == NULL) {
            NrfwPatchStop();
            if (g_realVersionDll) {
                FreeLibrary(g_realVersionDll);
                g_realVersionDll = NULL;
            }
        }
    }
    return TRUE;
}
