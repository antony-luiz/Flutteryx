#include "splash.h"

#include <dwmapi.h>
#include <shlobj.h>

#include <fstream>
#include <sstream>
#include <string>

#include "resource.h"

namespace {

HWND g_splash = nullptr;
HBITMAP g_bitmap = nullptr;
HANDLE g_instance_mutex = nullptr;

constexpr const wchar_t kSplashClass[] = L"FLUTTERYX_SPLASH";
constexpr const wchar_t kMainClass[] = L"FLUTTER_RUNNER_WIN32_WINDOW";
constexpr const wchar_t kMutexName[] = L"Local\\Flutteryx.SingleInstance";

LRESULT CALLBACK SplashProc(HWND hwnd, UINT message, WPARAM wparam, LPARAM lparam) {
  if (message == WM_PAINT && g_bitmap) {
    PAINTSTRUCT ps;
    HDC hdc = ::BeginPaint(hwnd, &ps);
    RECT rc;
    ::GetClientRect(hwnd, &rc);
    HDC mem = ::CreateCompatibleDC(hdc);
    HGDIOBJ old = ::SelectObject(mem, g_bitmap);
    BITMAP bm;
    ::GetObject(g_bitmap, sizeof(bm), &bm);
    ::SetStretchBltMode(hdc, HALFTONE);
    ::StretchBlt(hdc, 0, 0, rc.right, rc.bottom, mem, 0, 0, bm.bmWidth, bm.bmHeight, SRCCOPY);
    ::SelectObject(mem, old);
    ::DeleteDC(mem);
    ::EndPaint(hwnd, &ps);
    return 0;
  }
  if (message == WM_ERASEBKGND) return 1;
  // Safety net: never leave the splash on screen if Dart doesn't close it.
  if (message == WM_TIMER) {
    CloseSplash();
    return 0;
  }
  return ::DefWindowProc(hwnd, message, wparam, lparam);
}

BOOL CALLBACK FindMainWindow(HWND hwnd, LPARAM lparam) {
  wchar_t cls[64] = {};
  ::GetClassNameW(hwnd, cls, 64);
  if (std::wstring(cls) != kMainClass) return TRUE;
  wchar_t title[256] = {};
  ::GetWindowTextW(hwnd, title, 256);
  if (std::wstring(title).rfind(L"Flutteryx", 0) != 0) return TRUE;
  DWORD pid = 0;
  ::GetWindowThreadProcessId(hwnd, &pid);
  if (pid == ::GetCurrentProcessId()) return TRUE;
  *reinterpret_cast<HWND*>(lparam) = hwnd;
  return FALSE;
}

// The app's language, as lib/app/i18n.dart resolves it: "language" in
// %APPDATA%\Flutteryx\settings.json ("pt" or "en"), else Windows' locale.
bool UsePortuguese() {
  PWSTR appdata = nullptr;
  if (SUCCEEDED(::SHGetKnownFolderPath(FOLDERID_RoamingAppData, 0, nullptr, &appdata))) {
    std::ifstream file(std::wstring(appdata) + L"\\Flutteryx\\settings.json");
    ::CoTaskMemFree(appdata);
    std::stringstream text;
    text << file.rdbuf();
    const std::string json = text.str();
    const size_t key = json.find("\"language\"");
    if (key != std::string::npos) {
      const size_t colon = json.find(':', key);
      const size_t open = colon == std::string::npos ? colon : json.find('"', colon);
      const size_t close = open == std::string::npos ? open : json.find('"', open + 1);
      if (close != std::string::npos) {
        const std::string value = json.substr(open + 1, close - open - 1);
        if (value == "pt") return true;
        if (value == "en") return false;
      }
    }
  }
  wchar_t locale[LOCALE_NAME_MAX_LENGTH] = {};
  ::GetUserDefaultLocaleName(locale, LOCALE_NAME_MAX_LENGTH);
  return ::_wcsnicmp(locale, L"pt", 2) == 0;
}

}  // namespace

void ShowSplash(HINSTANCE instance) {
  const int image = UsePortuguese() ? IDB_SPLASH : IDB_SPLASH_EN;
  g_bitmap = static_cast<HBITMAP>(::LoadImage(instance, MAKEINTRESOURCE(image),
                                              IMAGE_BITMAP, 0, 0, LR_CREATEDIBSECTION));
  if (!g_bitmap) return;
  WNDCLASS wc = {};
  wc.lpfnWndProc = SplashProc;
  wc.hInstance = instance;
  wc.lpszClassName = kSplashClass;
  wc.hCursor = ::LoadCursor(nullptr, IDC_APPSTARTING);
  ::RegisterClass(&wc);

  // 420x260 logical pixels (the bitmap is 2x), centered on the work area.
  const UINT dpi = ::GetDpiForSystem();
  const int w = ::MulDiv(420, dpi, 96);
  const int h = ::MulDiv(260, dpi, 96);
  RECT work;
  ::SystemParametersInfo(SPI_GETWORKAREA, 0, &work, 0);
  const int x = work.left + (work.right - work.left - w) / 2;
  const int y = work.top + (work.bottom - work.top - h) / 2;

  g_splash = ::CreateWindowEx(WS_EX_TOOLWINDOW | WS_EX_TOPMOST, kSplashClass, L"Flutteryx",
                              WS_POPUP, x, y, w, h, nullptr, nullptr, instance, nullptr);
  if (!g_splash) return;
  // Rounded corners on Windows 11 (DWMWA_WINDOW_CORNER_PREFERENCE = 33,
  // DWMWCP_ROUND = 2); ignored elsewhere.
  const int round = 2;
  ::DwmSetWindowAttribute(g_splash, 33, &round, sizeof(round));
  ::ShowWindow(g_splash, SW_SHOWNORMAL);
  ::UpdateWindow(g_splash);
  ::SetTimer(g_splash, 1, 20000, nullptr);
}

void CloseSplash() {
  if (g_splash) {
    ::DestroyWindow(g_splash);
    g_splash = nullptr;
  }
  if (g_bitmap) {
    ::DeleteObject(g_bitmap);
    g_bitmap = nullptr;
  }
}

void ReleaseInstance() {
  if (g_instance_mutex) {
    ::ReleaseMutex(g_instance_mutex);
    ::CloseHandle(g_instance_mutex);
    g_instance_mutex = nullptr;
  }
}

bool ActivateRunningInstance() {
  g_instance_mutex = ::CreateMutexW(nullptr, TRUE, kMutexName);
  if (::GetLastError() != ERROR_ALREADY_EXISTS) return false;
  HWND existing = nullptr;
  ::EnumWindows(FindMainWindow, reinterpret_cast<LPARAM>(&existing));
  if (existing) {
    // The app is locked maximized.
    ::ShowWindow(existing, ::IsIconic(existing) ? SW_RESTORE : SW_SHOW);
    ::ShowWindow(existing, SW_MAXIMIZE);
    ::SetForegroundWindow(existing);
  }
  return true;
}
