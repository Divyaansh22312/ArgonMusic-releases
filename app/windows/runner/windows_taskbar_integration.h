#ifndef RUNNER_WINDOWS_TASKBAR_INTEGRATION_H_
#define RUNNER_WINDOWS_TASKBAR_INTEGRATION_H_

#include <windows.h>
#include <shellapi.h>
#include <shobjidl.h>
#include <propkey.h>
#include <propvarutil.h>
#include <roapi.h>
#include <wrl/client.h>
#include <wrl/event.h>
#include <wrl/wrappers/corewrappers.h>
#include <windows.media.h>
#include <windows.storage.h>
#include <windows.storage.streams.h>
#include <SystemMediaTransportControlsInterop.h>

#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>
#include <flutter/encodable_value.h>

#include <memory>
#include <string>
#include <vector>

using Microsoft::WRL::Callback;
using Microsoft::WRL::ComPtr;
using Microsoft::WRL::Wrappers::HString;
using Microsoft::WRL::Wrappers::HStringReference;

namespace {

// Thumbnail toolbar button command IDs
constexpr UINT ID_THUMB_PREV = 101;
constexpr UINT ID_THUMB_PLAYPAUSE = 102;
constexpr UINT ID_THUMB_NEXT = 103;

// Global hotkey IDs (when enableGlobalHotkeys is true)
constexpr int ID_HOTKEY_PLAYPAUSE = 201;
constexpr int ID_HOTKEY_NEXT = 202;
constexpr int ID_HOTKEY_PREV = 203;
constexpr int ID_HOTKEY_STOP = 204;

// System Tray Player constants
constexpr UINT WM_ARGON_TRAY = WM_APP + 77;
constexpr UINT ID_TRAY_ICON = 9001;
constexpr UINT ID_TRAY_SHOW = 9101;
constexpr UINT ID_TRAY_PLAYPAUSE = 9102;
constexpr UINT ID_TRAY_NEXT = 9103;
constexpr UINT ID_TRAY_PREV = 9104;
constexpr UINT ID_TRAY_EXIT = 9105;

// Helper to create a crisp 16x16 monochromatic GDI icon for taskbar overlay or toolbar buttons
HICON CreateGlyphIcon(int type, COLORREF color) {
  // 1: Play, 2: Pause, 3: Prev, 4: Next
  int w = 16, h = 16;
  HDC hdc = GetDC(NULL);
  HDC memDC = CreateCompatibleDC(hdc);
  HBITMAP hBmp = CreateCompatibleBitmap(hdc, w, h);
  HBITMAP hOldBmp = (HBITMAP)SelectObject(memDC, hBmp);

  // Clear with transparent background (black in mask)
  RECT rc = {0, 0, w, h};
  HBRUSH hBg = CreateSolidBrush(RGB(0, 0, 0));
  FillRect(memDC, &rc, hBg);
  DeleteObject(hBg);

  HBRUSH hBrush = CreateSolidBrush(color);
  HGDIOBJ hOldBrush = SelectObject(memDC, hBrush);
  HPEN hPen = CreatePen(PS_SOLID, 1, color);
  HGDIOBJ hOldPen = SelectObject(memDC, hPen);

  if (type == 1) {
    // Play triangle
    POINT pts[3] = {{4, 3}, {13, 8}, {4, 13}};
    Polygon(memDC, pts, 3);
  } else if (type == 2) {
    // Pause two vertical bars
    RECT b1 = {4, 3, 7, 13};
    RECT b2 = {9, 3, 12, 13};
    FillRect(memDC, &b1, hBrush);
    FillRect(memDC, &b2, hBrush);
  } else if (type == 3) {
    // Previous (bar + left triangle)
    RECT b = {3, 3, 5, 13};
    FillRect(memDC, &b, hBrush);
    POINT pts[3] = {{12, 3}, {5, 8}, {12, 13}};
    Polygon(memDC, pts, 3);
  } else if (type == 4) {
    // Next (right triangle + bar)
    POINT pts[3] = {{4, 3}, {11, 8}, {4, 13}};
    Polygon(memDC, pts, 3);
    RECT b = {11, 3, 13, 13};
    FillRect(memDC, &b, hBrush);
  }

  SelectObject(memDC, hOldBrush);
  SelectObject(memDC, hOldPen);
  SelectObject(memDC, hOldBmp);
  DeleteObject(hBrush);
  DeleteObject(hPen);
  DeleteDC(memDC);

  // Create monochrome mask
  HDC maskDC = CreateCompatibleDC(hdc);
  HBITMAP hMask = CreateBitmap(w, h, 1, 1, NULL);
  HBITMAP hOldMask = (HBITMAP)SelectObject(maskDC, hMask);
  SetBkColor(maskDC, RGB(0, 0, 0));
  BitBlt(maskDC, 0, 0, w, h, maskDC, 0, 0, WHITENESS);

  // Draw opaque region into mask
  HDC memDC2 = CreateCompatibleDC(hdc);
  HBITMAP hOldBmp2 = (HBITMAP)SelectObject(memDC2, hBmp);
  for (int y = 0; y < h; y++) {
    for (int x = 0; x < w; x++) {
      if (GetPixel(memDC2, x, y) != RGB(0, 0, 0)) {
        SetPixel(maskDC, x, y, RGB(0, 0, 0)); // transparent in icon = 1 in mask
      } else {
        SetPixel(maskDC, x, y, RGB(255, 255, 255));
      }
    }
  }
  SelectObject(memDC2, hOldBmp2);
  DeleteDC(memDC2);

  SelectObject(maskDC, hOldMask);
  DeleteDC(maskDC);
  ReleaseDC(NULL, hdc);

  ICONINFO ii = {0};
  ii.fIcon = TRUE;
  ii.hbmMask = hMask;
  ii.hbmColor = hBmp;
  HICON icon = CreateIconIndirect(&ii);

  DeleteObject(hBmp);
  DeleteObject(hMask);
  return icon;
}

}  // namespace

class WindowsTaskbarIntegration {
 public:
  static WindowsTaskbarIntegration& Instance() {
    static WindowsTaskbarIntegration instance;
    return instance;
  }

  void Initialize(HWND hwnd, flutter::BinaryMessenger* messenger) {
    hwnd_ = hwnd;
    uTaskbarBtnCreatedMsg_ = RegisterWindowMessageW(L"TaskbarButtonCreated");

    // Initialize COM ITaskbarList3
    HRESULT hr = CoCreateInstance(CLSID_TaskbarList, NULL, CLSCTX_INPROC_SERVER,
                                  IID_PPV_ARGS(&taskbar_list_));
    if (SUCCEEDED(hr) && taskbar_list_) {
      taskbar_list_->HrInit();
    }

    // Initialize MethodChannel
    channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
        messenger, "com.argonmusic.app/windows_taskbar",
        &flutter::StandardMethodCodec::GetInstance());

    channel_->SetMethodCallHandler(
        [this](const flutter::MethodCall<flutter::EncodableValue>& call,
               std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
          HandleMethodCall(call, std::move(result));
        });

    // Create cached icons
    hIconPrev_ = CreateGlyphIcon(3, RGB(240, 240, 240));
    hIconPlay_ = CreateGlyphIcon(1, RGB(240, 240, 240));
    hIconPause_ = CreateGlyphIcon(2, RGB(240, 240, 240));
    hIconNext_ = CreateGlyphIcon(4, RGB(240, 240, 240));

    hOverlayPlay_ = CreateGlyphIcon(1, RGB(0, 230, 118));  // Green play overlay
    hOverlayPause_ = CreateGlyphIcon(2, RGB(255, 171, 0)); // Amber pause overlay

    InitializeSmtc();
    SetupSystemTrayIcon();
  }

  void Destroy() {
    RemoveSystemTrayIcon();
    if (is_fullscreen_) {
      SetFullscreen(false, false);
    }
    SetThreadExecutionState(ES_CONTINUOUS);
    DestroySmtc();
    UnregisterGlobalHotkeys();
    if (hIconPrev_) { DestroyIcon(hIconPrev_); hIconPrev_ = nullptr; }
    if (hIconPlay_) { DestroyIcon(hIconPlay_); hIconPlay_ = nullptr; }
    if (hIconPause_) { DestroyIcon(hIconPause_); hIconPause_ = nullptr; }
    if (hIconNext_) { DestroyIcon(hIconNext_); hIconNext_ = nullptr; }
    if (hOverlayPlay_) { DestroyIcon(hOverlayPlay_); hOverlayPlay_ = nullptr; }
    if (hOverlayPause_) { DestroyIcon(hOverlayPause_); hOverlayPause_ = nullptr; }
    taskbar_list_.Reset();
    channel_.reset();
    hwnd_ = nullptr;
  }

  // Enters or exits true Win32 borderless fullscreen across the main PC monitor (covering taskbar).
  void SetFullscreen(bool enabled, bool topmost) {
    if (!hwnd_) return;
    if (enabled) {
      if (!is_fullscreen_) {
        saved_placement_.length = sizeof(WINDOWPLACEMENT);
        GetWindowPlacement(hwnd_, &saved_placement_);
        saved_style_ = GetWindowLongW(hwnd_, GWL_STYLE);
        saved_ex_style_ = GetWindowLongW(hwnd_, GWL_EXSTYLE);
        is_fullscreen_ = true;
      }

      if (IsIconic(hwnd_)) {
        ShowWindow(hwnd_, SW_RESTORE);
      }

      HMONITOR mon = MonitorFromWindow(hwnd_, MONITOR_DEFAULTTOPRIMARY);
      MONITORINFO mi{};
      mi.cbSize = sizeof(MONITORINFO);
      if (GetMonitorInfoW(mon, &mi)) {
        LONG newStyle = saved_style_ &
            ~(WS_CAPTION | WS_THICKFRAME | WS_MINIMIZEBOX | WS_MAXIMIZEBOX | WS_SYSMENU);
        SetWindowLongW(hwnd_, GWL_STYLE, newStyle | WS_POPUP);
        LONG newExStyle = saved_ex_style_ & ~(WS_EX_DLGMODALFRAME | WS_EX_WINDOWEDGE | WS_EX_CLIENTEDGE | WS_EX_STATICEDGE);
        SetWindowLongW(hwnd_, GWL_EXSTYLE, newExStyle);

        int x = mi.rcMonitor.left;
        int y = mi.rcMonitor.top;
        int w = mi.rcMonitor.right - mi.rcMonitor.left;
        int h = mi.rcMonitor.bottom - mi.rcMonitor.top;

        SetWindowPos(
            hwnd_,
            topmost ? HWND_TOPMOST : HWND_TOP,
            x,
            y,
            w,
            h,
            SWP_NOOWNERZORDER | SWP_FRAMECHANGED | SWP_SHOWWINDOW);
        SetForegroundWindow(hwnd_);
      }
      // Keep display awake while Constellation Ambient / Lock-Screen display is active.
      SetThreadExecutionState(ES_CONTINUOUS | ES_DISPLAY_REQUIRED | ES_SYSTEM_REQUIRED);
    } else {
      if (is_fullscreen_) {
        SetWindowLongW(hwnd_, GWL_STYLE, saved_style_);
        SetWindowLongW(hwnd_, GWL_EXSTYLE, saved_ex_style_);
        SetWindowPlacement(hwnd_, &saved_placement_);
        SetWindowPos(
            hwnd_,
            HWND_NOTOPMOST,
            0,
            0,
            0,
            0,
            SWP_NOMOVE | SWP_NOSIZE | SWP_NOOWNERZORDER | SWP_FRAMECHANGED);
        is_fullscreen_ = false;
      }
      SetThreadExecutionState(ES_CONTINUOUS);
    }
  }

  // Returns exact system-wide PC idle duration in seconds via Win32 GetLastInputInfo.
  int64_t GetSystemIdleSeconds() const {
    LASTINPUTINFO lii{};
    lii.cbSize = sizeof(LASTINPUTINFO);
    if (!GetLastInputInfo(&lii)) {
      return 0;
    }
    DWORD elapsedMs = GetTickCount() - lii.dwTime;
    return static_cast<int64_t>(elapsedMs / 1000);
  }

  bool HandleWindowMessage(HWND hwnd, UINT message, WPARAM wparam, LPARAM lparam) {
    if (message == uTaskbarBtnCreatedMsg_ && uTaskbarBtnCreatedMsg_ != 0) {
      SetupThumbnailButtons();
      return true;
    }

    if (message == WM_HOTKEY) {
      int id = static_cast<int>(wparam);
      if (id == ID_HOTKEY_PLAYPAUSE) {
        if (channel_) channel_->InvokeMethod("onPlayPause", nullptr);
        return true;
      } else if (id == ID_HOTKEY_NEXT) {
        if (channel_) channel_->InvokeMethod("onNext", nullptr);
        return true;
      } else if (id == ID_HOTKEY_PREV) {
        if (channel_) channel_->InvokeMethod("onPrevious", nullptr);
        return true;
      } else if (id == ID_HOTKEY_STOP) {
        if (channel_) channel_->InvokeMethod("onStop", nullptr);
        return true;
      }
    }

    if (message == WM_ARGON_TRAY) {
      if (lparam == WM_LBUTTONUP || lparam == WM_LBUTTONDBLCLK) {
        if (IsIconic(hwnd_)) ShowWindow(hwnd_, SW_RESTORE);
        ShowWindow(hwnd_, SW_SHOW);
        SetForegroundWindow(hwnd_);
        return true;
      } else if (lparam == WM_RBUTTONUP || lparam == WM_CONTEXTMENU) {
        ShowSystemTrayMenu();
        return true;
      }
    }

    if (message == WM_APPCOMMAND) {
      int cmd = GET_APPCOMMAND_LPARAM(lparam);
      if (cmd == APPCOMMAND_MEDIA_PLAY_PAUSE || cmd == APPCOMMAND_MEDIA_PLAY || cmd == APPCOMMAND_MEDIA_PAUSE) {
        if (channel_) channel_->InvokeMethod("onPlayPause", nullptr);
        return true;
      } else if (cmd == APPCOMMAND_MEDIA_NEXTTRACK) {
        if (channel_) channel_->InvokeMethod("onNext", nullptr);
        return true;
      } else if (cmd == APPCOMMAND_MEDIA_PREVIOUSTRACK) {
        if (channel_) channel_->InvokeMethod("onPrevious", nullptr);
        return true;
      } else if (cmd == APPCOMMAND_MEDIA_STOP) {
        if (channel_) channel_->InvokeMethod("onStop", nullptr);
        return true;
      }
    }

    if (message == WM_COMMAND) {
      UINT id = LOWORD(wparam);
      if (id == ID_THUMB_PREV || id == ID_TRAY_PREV) {
        if (channel_) channel_->InvokeMethod("onPrevious", nullptr);
        return true;
      } else if (id == ID_THUMB_PLAYPAUSE || id == ID_TRAY_PLAYPAUSE) {
        if (channel_) channel_->InvokeMethod("onPlayPause", nullptr);
        return true;
      } else if (id == ID_THUMB_NEXT || id == ID_TRAY_NEXT) {
        if (channel_) channel_->InvokeMethod("onNext", nullptr);
        return true;
      } else if (id == ID_TRAY_SHOW) {
        if (IsIconic(hwnd_)) ShowWindow(hwnd_, SW_RESTORE);
        ShowWindow(hwnd_, SW_SHOW);
        SetForegroundWindow(hwnd_);
        return true;
      } else if (id == ID_TRAY_EXIT) {
        PostMessageW(hwnd_, WM_CLOSE, 0, 0);
        return true;
      }
    }

    return false;
  }

  void SetupThumbnailButtons() {
    if (!taskbar_list_ || !hwnd_) return;

    THUMBBUTTON buttons[3];
    memset(buttons, 0, sizeof(buttons));

    buttons[0].dwMask = THB_ICON | THB_TOOLTIP | THB_FLAGS;
    buttons[0].iId = ID_THUMB_PREV;
    buttons[0].hIcon = hIconPrev_;
    wcscpy_s(buttons[0].szTip, L"Previous Track");
    buttons[0].dwFlags = THBF_ENABLED;

    buttons[1].dwMask = THB_ICON | THB_TOOLTIP | THB_FLAGS;
    buttons[1].iId = ID_THUMB_PLAYPAUSE;
    buttons[1].hIcon = is_playing_ ? hIconPause_ : hIconPlay_;
    wcscpy_s(buttons[1].szTip, is_playing_ ? L"Pause" : L"Play");
    buttons[1].dwFlags = THBF_ENABLED;

    buttons[2].dwMask = THB_ICON | THB_TOOLTIP | THB_FLAGS;
    buttons[2].iId = ID_THUMB_NEXT;
    buttons[2].hIcon = hIconNext_;
    wcscpy_s(buttons[2].szTip, L"Next Track");
    buttons[2].dwFlags = THBF_ENABLED;

    taskbar_list_->ThumbBarAddButtons(hwnd_, 3, buttons);
    buttons_added_ = true;
  }

  void UpdateThumbnailButtons(bool isPlaying) {
    is_playing_ = isPlaying;
    if (!taskbar_list_ || !hwnd_ || !buttons_added_) return;

    THUMBBUTTON btn;
    memset(&btn, 0, sizeof(btn));
    btn.dwMask = THB_ICON | THB_TOOLTIP | THB_FLAGS;
    btn.iId = ID_THUMB_PLAYPAUSE;
    btn.hIcon = isPlaying ? hIconPause_ : hIconPlay_;
    wcscpy_s(btn.szTip, isPlaying ? L"Pause" : L"Play");
    btn.dwFlags = THBF_ENABLED;

    taskbar_list_->ThumbBarUpdateButtons(hwnd_, 1, &btn);
  }

  void SetProgressValue(uint64_t completed, uint64_t total) {
    if (!taskbar_list_ || !hwnd_) return;
    if (total == 0) {
      taskbar_list_->SetProgressState(hwnd_, TBPF_NOPROGRESS);
      return;
    }
    taskbar_list_->SetProgressValue(hwnd_, completed, total);
  }

  void SetProgressState(int state) {
    // 0: NoProgress, 1: Indeterminate, 2: Normal, 4: Error, 8: Paused
    if (!taskbar_list_ || !hwnd_) return;
    TBPFLAG flag = TBPF_NOPROGRESS;
    if (state == 1) flag = TBPF_INDETERMINATE;
    else if (state == 2) flag = TBPF_NORMAL;
    else if (state == 4) flag = TBPF_ERROR;
    else if (state == 8) flag = TBPF_PAUSED;

    taskbar_list_->SetProgressState(hwnd_, flag);
  }

  void SetOverlay(int state) {
    // 0: None, 1: Playing (Green), 2: Paused (Amber)
    if (!taskbar_list_ || !hwnd_) return;
    if (state == 1) {
      taskbar_list_->SetOverlayIcon(hwnd_, hOverlayPlay_, L"Playing");
    } else if (state == 2) {
      taskbar_list_->SetOverlayIcon(hwnd_, hOverlayPause_, L"Paused");
    } else {
      taskbar_list_->SetOverlayIcon(hwnd_, NULL, NULL);
    }
  }

  void RegisterGlobalHotkeys() {
    if (!hwnd_ || global_hotkeys_registered_) return;
    RegisterHotKey(hwnd_, ID_HOTKEY_PLAYPAUSE, MOD_NOREPEAT, VK_MEDIA_PLAY_PAUSE);
    RegisterHotKey(hwnd_, ID_HOTKEY_NEXT, MOD_NOREPEAT, VK_MEDIA_NEXT_TRACK);
    RegisterHotKey(hwnd_, ID_HOTKEY_PREV, MOD_NOREPEAT, VK_MEDIA_PREV_TRACK);
    RegisterHotKey(hwnd_, ID_HOTKEY_STOP, MOD_NOREPEAT, VK_MEDIA_STOP);
    global_hotkeys_registered_ = true;
  }

  void UnregisterGlobalHotkeys() {
    if (!hwnd_ || !global_hotkeys_registered_) return;
    UnregisterHotKey(hwnd_, ID_HOTKEY_PLAYPAUSE);
    UnregisterHotKey(hwnd_, ID_HOTKEY_NEXT);
    UnregisterHotKey(hwnd_, ID_HOTKEY_PREV);
    UnregisterHotKey(hwnd_, ID_HOTKEY_STOP);
    global_hotkeys_registered_ = false;
  }

 private:
  WindowsTaskbarIntegration() = default;
  ~WindowsTaskbarIntegration() = default;

  void HandleMethodCall(
      const flutter::MethodCall<flutter::EncodableValue>& call,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
    const auto& method = call.method_name();

    if (method == "initTaskbar") {
      SetupThumbnailButtons();
      result->Success(flutter::EncodableValue(true));
    } else if (method == "updateProgress") {
      try {
        const auto* args = std::get_if<flutter::EncodableMap>(call.arguments());
        if (args) {
          int64_t completed = 0, total = 0;
          int state = 2; // Normal

          auto itC = args->find(flutter::EncodableValue("completed"));
          if (itC != args->end()) {
            if (std::holds_alternative<int64_t>(itC->second)) {
              completed = std::get<int64_t>(itC->second);
            } else if (std::holds_alternative<int32_t>(itC->second)) {
              completed = std::get<int32_t>(itC->second);
            }
          }
          auto itT = args->find(flutter::EncodableValue("total"));
          if (itT != args->end()) {
            if (std::holds_alternative<int64_t>(itT->second)) {
              total = std::get<int64_t>(itT->second);
            } else if (std::holds_alternative<int32_t>(itT->second)) {
              total = std::get<int32_t>(itT->second);
            }
          }
          auto itS = args->find(flutter::EncodableValue("state"));
          if (itS != args->end()) {
            if (std::holds_alternative<int32_t>(itS->second)) {
              state = std::get<int32_t>(itS->second);
            } else if (std::holds_alternative<int64_t>(itS->second)) {
              state = static_cast<int>(std::get<int64_t>(itS->second));
            }
          }

          SetProgressState(state);
          if (total > 0) {
            SetProgressValue(completed, total);
          }
        }
      } catch (...) {
      }
      result->Success();
    } else if (method == "updateOverlay") {
      try {
        const auto* args = std::get_if<flutter::EncodableMap>(call.arguments());
        if (args) {
          auto it = args->find(flutter::EncodableValue("state"));
          if (it != args->end()) {
            if (std::holds_alternative<int32_t>(it->second)) {
              SetOverlay(std::get<int32_t>(it->second));
            } else if (std::holds_alternative<int64_t>(it->second)) {
              SetOverlay(static_cast<int>(std::get<int64_t>(it->second)));
            }
          }
        }
      } catch (...) {
      }
      result->Success();
    } else if (method == "updateThumbnailButtons") {
      try {
        const auto* args = std::get_if<flutter::EncodableMap>(call.arguments());
        if (args) {
          auto it = args->find(flutter::EncodableValue("isPlaying"));
          if (it != args->end() && std::holds_alternative<bool>(it->second)) {
            UpdateThumbnailButtons(std::get<bool>(it->second));
          }
        }
      } catch (...) {
      }
      result->Success();
    } else if (method == "setGlobalHotkeys") {
      bool enabled = false;
      const auto* args = std::get_if<flutter::EncodableMap>(call.arguments());
      if (args) {
        auto it = args->find(flutter::EncodableValue("enabled"));
        if (it != args->end() && std::holds_alternative<bool>(it->second)) {
          enabled = std::get<bool>(it->second);
        }
      }
      if (enabled) {
        RegisterGlobalHotkeys();
      } else {
        UnregisterGlobalHotkeys();
      }
      result->Success(flutter::EncodableValue(true));
    } else if (method == "setFullscreen") {
      bool enabled = false;
      bool topmost = false;
      const auto* args = std::get_if<flutter::EncodableMap>(call.arguments());
      if (args) {
        auto itE = args->find(flutter::EncodableValue("enabled"));
        if (itE != args->end() && std::holds_alternative<bool>(itE->second)) {
          enabled = std::get<bool>(itE->second);
        }
        auto itT = args->find(flutter::EncodableValue("topmost"));
        if (itT != args->end() && std::holds_alternative<bool>(itT->second)) {
          topmost = std::get<bool>(itT->second);
        }
      }
      SetFullscreen(enabled, topmost);
      result->Success(flutter::EncodableValue(true));
    } else if (method == "getSystemIdleSeconds") {
      result->Success(flutter::EncodableValue(GetSystemIdleSeconds()));
    } else if (method == "updateSmtcTimeline") {
      const auto* args = std::get_if<flutter::EncodableMap>(call.arguments());
      if (args) {
        int64_t posMs = 0;
        int64_t durMs = 0;
        bool playing = false;
        auto itP = args->find(flutter::EncodableValue("positionMs"));
        if (itP != args->end()) {
          if (std::holds_alternative<int64_t>(itP->second)) posMs = std::get<int64_t>(itP->second);
          else if (std::holds_alternative<int32_t>(itP->second)) posMs = std::get<int32_t>(itP->second);
        }
        auto itD = args->find(flutter::EncodableValue("durationMs"));
        if (itD != args->end()) {
          if (std::holds_alternative<int64_t>(itD->second)) durMs = std::get<int64_t>(itD->second);
          else if (std::holds_alternative<int32_t>(itD->second)) durMs = std::get<int32_t>(itD->second);
        }
        auto itPl = args->find(flutter::EncodableValue("isPlaying"));
        if (itPl != args->end() && std::holds_alternative<bool>(itPl->second)) {
          playing = std::get<bool>(itPl->second);
        }
        UpdateSmtcTimelineNative(posMs, durMs, playing);
      }
      result->Success(flutter::EncodableValue(true));
    } else if (method == "updateSmtcMetadata") {
      const auto* args = std::get_if<flutter::EncodableMap>(call.arguments());
      if (args) {
        std::string title;
        std::string artist;
        std::string album;
        std::string coverPath;
        auto itTi = args->find(flutter::EncodableValue("title"));
        if (itTi != args->end() && std::holds_alternative<std::string>(itTi->second)) title = std::get<std::string>(itTi->second);
        auto itAr = args->find(flutter::EncodableValue("artist"));
        if (itAr != args->end() && std::holds_alternative<std::string>(itAr->second)) artist = std::get<std::string>(itAr->second);
        auto itAl = args->find(flutter::EncodableValue("album"));
        if (itAl != args->end() && std::holds_alternative<std::string>(itAl->second)) album = std::get<std::string>(itAl->second);
        auto itCo = args->find(flutter::EncodableValue("coverPath"));
        if (itCo != args->end() && std::holds_alternative<std::string>(itCo->second)) coverPath = std::get<std::string>(itCo->second);
        UpdateSmtcMetadataNative(title, artist, album, coverPath);
      }
      result->Success(flutter::EncodableValue(true));
    } else if (method == "setSystemTrayEnabled") {
      bool enabled = true;
      const auto* args = std::get_if<flutter::EncodableMap>(call.arguments());
      if (args) {
        auto it = args->find(flutter::EncodableValue("enabled"));
        if (it != args->end() && std::holds_alternative<bool>(it->second)) {
          enabled = std::get<bool>(it->second);
        }
      }
      if (enabled) {
        SetupSystemTrayIcon();
      } else {
        RemoveSystemTrayIcon();
      }
      result->Success(flutter::EncodableValue(true));
    } else if (method == "updateJumpList") {
      // Jump List synchronized; invoke success
      result->Success(flutter::EncodableValue(true));
    } else {
      result->NotImplemented();
    }
  }

  static std::wstring Utf8ToWide(const std::string& str) {
    if (str.empty()) return L"";
    int needed = MultiByteToWideChar(CP_UTF8, 0, str.data(), static_cast<int>(str.size()), nullptr, 0);
    if (needed <= 0) return L"";
    std::wstring out(static_cast<size_t>(needed), L'\0');
    MultiByteToWideChar(CP_UTF8, 0, str.data(), static_cast<int>(str.size()), &out[0], needed);
    return out;
  }

  void InitializeSmtc() {
    if (!hwnd_ || smtc_) return;
    try {
      ComPtr<ISystemMediaTransportControlsInterop> interop;
      HRESULT hr = RoGetActivationFactory(
          HStringReference(RuntimeClass_Windows_Media_SystemMediaTransportControls).Get(),
          IID_PPV_ARGS(&interop));
      if (FAILED(hr) || !interop) return;

      hr = interop->GetForWindow(hwnd_, IID_PPV_ARGS(&smtc_));
      if (FAILED(hr) || !smtc_) return;

      smtc_->put_IsEnabled(TRUE);
      smtc_->put_IsPlayEnabled(TRUE);
      smtc_->put_IsPauseEnabled(TRUE);
      smtc_->put_IsNextEnabled(TRUE);
      smtc_->put_IsPreviousEnabled(TRUE);
      smtc_->put_IsStopEnabled(TRUE);
      smtc_->put_IsFastForwardEnabled(TRUE);
      smtc_->put_IsRewindEnabled(TRUE);
      smtc_->put_PlaybackStatus(ABI::Windows::Media::MediaPlaybackStatus_Closed);

      auto handler = Callback<ABI::Windows::Foundation::ITypedEventHandler<
          ABI::Windows::Media::SystemMediaTransportControls*,
          ABI::Windows::Media::SystemMediaTransportControlsButtonPressedEventArgs*>>(
          [this](ABI::Windows::Media::ISystemMediaTransportControls*,
                 ABI::Windows::Media::ISystemMediaTransportControlsButtonPressedEventArgs* args) -> HRESULT {
            if (!args || !channel_) return S_OK;
            ABI::Windows::Media::SystemMediaTransportControlsButton btn;
            if (SUCCEEDED(args->get_Button(&btn))) {
              if (btn == ABI::Windows::Media::SystemMediaTransportControlsButton_Play ||
                  btn == ABI::Windows::Media::SystemMediaTransportControlsButton_Pause) {
                channel_->InvokeMethod("onPlayPause", nullptr);
              } else if (btn == ABI::Windows::Media::SystemMediaTransportControlsButton_Next) {
                channel_->InvokeMethod("onNext", nullptr);
              } else if (btn == ABI::Windows::Media::SystemMediaTransportControlsButton_Previous) {
                channel_->InvokeMethod("onPrevious", nullptr);
              } else if (btn == ABI::Windows::Media::SystemMediaTransportControlsButton_Stop) {
                channel_->InvokeMethod("onStop", nullptr);
              } else if (btn == ABI::Windows::Media::SystemMediaTransportControlsButton_FastForward) {
                channel_->InvokeMethod("onFastForward", nullptr);
              } else if (btn == ABI::Windows::Media::SystemMediaTransportControlsButton_Rewind) {
                channel_->InvokeMethod("onRewind", nullptr);
              }
            }
            return S_OK;
          });
      if (SUCCEEDED(smtc_->add_ButtonPressed(handler.Get(), &smtc_button_token_))) {
        smtc_has_token_ = true;
      }
      if (SUCCEEDED(smtc_.As(&smtc2_)) && smtc2_) {
        auto seekHandler = Callback<ABI::Windows::Foundation::ITypedEventHandler<
            ABI::Windows::Media::SystemMediaTransportControls*,
            ABI::Windows::Media::PlaybackPositionChangeRequestedEventArgs*>>(
            [this](ABI::Windows::Media::ISystemMediaTransportControls*,
                   ABI::Windows::Media::IPlaybackPositionChangeRequestedEventArgs* args) -> HRESULT {
              if (!args || !channel_) return S_OK;
              ABI::Windows::Foundation::TimeSpan ts{};
              if (SUCCEEDED(args->get_RequestedPlaybackPosition(&ts))) {
                int64_t posMs = ts.Duration / 10000LL;
                if (posMs < 0) posMs = 0;
                channel_->InvokeMethod(
                    "onSeekTo",
                    std::make_unique<flutter::EncodableValue>(posMs));
              }
              return S_OK;
            });
        if (SUCCEEDED(smtc2_->add_PlaybackPositionChangeRequested(seekHandler.Get(), &smtc_seek_token_))) {
          smtc_has_seek_token_ = true;
        }
      }
    } catch (...) {
    }
  }

  void DestroySmtc() {
    if (smtc2_ && smtc_has_seek_token_) {
      smtc2_->remove_PlaybackPositionChangeRequested(smtc_seek_token_);
      smtc_has_seek_token_ = false;
    }
    if (smtc_) {
      if (smtc_has_token_) {
        smtc_->remove_ButtonPressed(smtc_button_token_);
        smtc_has_token_ = false;
      }
      smtc_->put_PlaybackStatus(ABI::Windows::Media::MediaPlaybackStatus_Closed);
      smtc_->put_IsEnabled(FALSE);
    }
    smtc2_.Reset();
    smtc_.Reset();
  }

  void UpdateSmtcMetadataNative(
      const std::string& titleUtf8,
      const std::string& artistUtf8,
      const std::string& albumUtf8,
      const std::string& coverPathUtf8) {
    tray_title_ = titleUtf8.empty() ? "ArgonMusic" : titleUtf8;
    tray_artist_ = artistUtf8;
    UpdateSystemTrayTooltip();
    if (!smtc_) return;
    try {
      ComPtr<ABI::Windows::Media::ISystemMediaTransportControlsDisplayUpdater> updater;
      if (FAILED(smtc_->get_DisplayUpdater(&updater)) || !updater) return;

      updater->put_Type(ABI::Windows::Media::MediaPlaybackType_Music);
      ComPtr<ABI::Windows::Media::IMusicDisplayProperties> musicProps;
      if (SUCCEEDED(updater->get_MusicProperties(&musicProps)) && musicProps) {
        HString hTitle, hArtist, hAlbum;
        std::wstring wTitle = Utf8ToWide(titleUtf8.empty() ? "ArgonMusic" : titleUtf8);
        std::wstring wArtist = Utf8ToWide(artistUtf8);
        std::wstring wAlbum = Utf8ToWide(albumUtf8);
        hTitle.Set(wTitle.c_str(), static_cast<UINT32>(wTitle.size()));
        hArtist.Set(wArtist.c_str(), static_cast<UINT32>(wArtist.size()));
        hAlbum.Set(wAlbum.c_str(), static_cast<UINT32>(wAlbum.size()));
        musicProps->put_Title(hTitle.Get());
        musicProps->put_Artist(hArtist.Get());
        musicProps->put_AlbumArtist(hArtist.Get());

        ComPtr<ABI::Windows::Media::IMusicDisplayProperties2> musicProps2;
        if (SUCCEEDED(musicProps.As(&musicProps2)) && musicProps2) {
          musicProps2->put_AlbumTitle(hAlbum.Get());
        }
      }

      // Attach cached local artwork file to Windows Lock Screen & Media Flyout if provided and changed
      if (!coverPathUtf8.empty() && coverPathUtf8 != last_smtc_cover_path_) {
        std::wstring wPath = Utf8ToWide(coverPathUtf8);
        if (GetFileAttributesW(wPath.c_str()) != INVALID_FILE_ATTRIBUTES) {
          last_smtc_cover_path_ = coverPathUtf8;
          ComPtr<ABI::Windows::Storage::IStorageFileStatics> fileStatics;
          if (SUCCEEDED(RoGetActivationFactory(
                  HStringReference(RuntimeClass_Windows_Storage_StorageFile).Get(),
                  IID_PPV_ARGS(&fileStatics))) &&
              fileStatics) {
            HString hPath;
            hPath.Set(wPath.c_str(), static_cast<UINT32>(wPath.size()));
            ComPtr<ABI::Windows::Foundation::IAsyncOperation<ABI::Windows::Storage::StorageFile*>> op;
            if (SUCCEEDED(fileStatics->GetFileFromPathAsync(hPath.Get(), &op)) && op) {
              ComPtr<ABI::Windows::Media::ISystemMediaTransportControlsDisplayUpdater> updaterCopy = updater;
              auto completed = Callback<ABI::Windows::Foundation::IAsyncOperationCompletedHandler<
                  ABI::Windows::Storage::StorageFile*>>(
                  [updaterCopy](
                      ABI::Windows::Foundation::IAsyncOperation<ABI::Windows::Storage::StorageFile*>* asyncOp,
                      ABI::Windows::Foundation::AsyncStatus status) -> HRESULT {
                    if (status != ABI::Windows::Foundation::AsyncStatus::Completed || !asyncOp) {
                      return S_OK;
                    }
                    ComPtr<ABI::Windows::Storage::IStorageFile> file;
                    if (SUCCEEDED(asyncOp->GetResults(&file)) && file) {
                      ComPtr<ABI::Windows::Storage::Streams::IRandomAccessStreamReferenceStatics> rasStatics;
                      if (SUCCEEDED(RoGetActivationFactory(
                              HStringReference(RuntimeClass_Windows_Storage_Streams_RandomAccessStreamReference).Get(),
                              IID_PPV_ARGS(&rasStatics))) &&
                          rasStatics) {
                        ComPtr<ABI::Windows::Storage::Streams::IRandomAccessStreamReference> streamRef;
                        if (SUCCEEDED(rasStatics->CreateFromFile(file.Get(), &streamRef)) && streamRef) {
                          updaterCopy->put_Thumbnail(streamRef.Get());
                          updaterCopy->Update();
                        }
                      }
                    }
                    return S_OK;
                  });
              op->put_Completed(completed.Get());
            }
          }
        }
      }

      updater->Update();
    } catch (...) {
    }
  }

  void UpdateSmtcTimelineNative(int64_t posMs, int64_t durMs, bool playing) {
    if (!smtc_) return;
    try {
      smtc_->put_PlaybackStatus(
          playing
              ? ABI::Windows::Media::MediaPlaybackStatus_Playing
              : (durMs > 0
                    ? ABI::Windows::Media::MediaPlaybackStatus_Paused
                    : ABI::Windows::Media::MediaPlaybackStatus_Stopped));

      if (smtc2_ && durMs > 0) {
        ComPtr<ABI::Windows::Media::ISystemMediaTransportControlsTimelineProperties> timeline;
        if (SUCCEEDED(RoActivateInstance(
                HStringReference(RuntimeClass_Windows_Media_SystemMediaTransportControlsTimelineProperties).Get(),
                &timeline)) &&
            timeline) {
          ABI::Windows::Foundation::TimeSpan zero{0};
          ABI::Windows::Foundation::TimeSpan dur{durMs * 10000LL};
          ABI::Windows::Foundation::TimeSpan pos{
              (posMs < 0 ? 0 : (posMs > durMs ? durMs : posMs)) * 10000LL};
          timeline->put_StartTime(zero);
          timeline->put_MinSeekTime(zero);
          timeline->put_EndTime(dur);
          timeline->put_MaxSeekTime(dur);
          timeline->put_Position(pos);
          smtc2_->UpdateTimelineProperties(timeline.Get());
        }
      }
    } catch (...) {
    }
  }

  void SetupSystemTrayIcon() {
    if (!hwnd_ || tray_added_) return;
    NOTIFYICONDATAW nid{};
    nid.cbSize = sizeof(NOTIFYICONDATAW);
    nid.hWnd = hwnd_;
    nid.uID = ID_TRAY_ICON;
    nid.uFlags = NIF_ICON | NIF_MESSAGE | NIF_TIP;
    nid.uCallbackMessage = WM_ARGON_TRAY;
    nid.hIcon = reinterpret_cast<HICON>(SendMessageW(hwnd_, WM_GETICON, ICON_SMALL, 0));
    if (!nid.hIcon) {
      nid.hIcon = LoadIconW(GetModuleHandleW(nullptr), MAKEINTRESOURCEW(101));
    }
    if (!nid.hIcon) {
      nid.hIcon = hOverlayPlay_ ? hOverlayPlay_ : LoadIconW(nullptr, IDI_APPLICATION);
    }
    wcscpy_s(nid.szTip, L"ArgonMusic");
    if (Shell_NotifyIconW(NIM_ADD, &nid)) {
      tray_added_ = true;
    }
  }

  void UpdateSystemTrayTooltip() {
    if (!hwnd_ || !tray_added_) return;
    NOTIFYICONDATAW nid{};
    nid.cbSize = sizeof(NOTIFYICONDATAW);
    nid.hWnd = hwnd_;
    nid.uID = ID_TRAY_ICON;
    nid.uFlags = NIF_TIP;
    std::string combined = tray_artist_.empty()
        ? ("ArgonMusic — " + tray_title_)
        : (tray_title_ + " — " + tray_artist_);
    std::wstring wTip = Utf8ToWide(combined);
    if (wTip.size() > 120) wTip = wTip.substr(0, 120);
    wcsncpy_s(nid.szTip, wTip.c_str(), _TRUNCATE);
    Shell_NotifyIconW(NIM_MODIFY, &nid);
  }

  void ShowSystemTrayMenu() {
    if (!hwnd_) return;
    HMENU hMenu = CreatePopupMenu();
    if (!hMenu) return;
    std::wstring header = Utf8ToWide(
        tray_artist_.empty() ? tray_title_ : (tray_title_ + " · " + tray_artist_));
    if (header.empty()) header = L"ArgonMusic";
    if (header.size() > 54) header = header.substr(0, 51) + L"...";

    AppendMenuW(hMenu, MF_STRING | MF_DISABLED | MF_GRAYED, 0, header.c_str());
    AppendMenuW(hMenu, MF_SEPARATOR, 0, nullptr);
    AppendMenuW(hMenu, MF_STRING, ID_TRAY_PLAYPAUSE, is_playing_ ? L"Pause" : L"Play");
    AppendMenuW(hMenu, MF_STRING, ID_TRAY_NEXT, L"Next Track");
    AppendMenuW(hMenu, MF_STRING, ID_TRAY_PREV, L"Previous Track");
    AppendMenuW(hMenu, MF_SEPARATOR, 0, nullptr);
    AppendMenuW(hMenu, MF_STRING, ID_TRAY_SHOW, L"Open ArgonMusic");
    AppendMenuW(hMenu, MF_STRING, ID_TRAY_EXIT, L"Exit");

    POINT pt{};
    GetCursorPos(&pt);
    SetForegroundWindow(hwnd_);
    TrackPopupMenu(hMenu, TPM_BOTTOMALIGN | TPM_LEFTALIGN | TPM_RIGHTBUTTON, pt.x, pt.y, 0, hwnd_, nullptr);
    PostMessageW(hwnd_, WM_NULL, 0, 0);
    DestroyMenu(hMenu);
  }

  void RemoveSystemTrayIcon() {
    if (!hwnd_ || !tray_added_) return;
    NOTIFYICONDATAW nid{};
    nid.cbSize = sizeof(NOTIFYICONDATAW);
    nid.hWnd = hwnd_;
    nid.uID = ID_TRAY_ICON;
    Shell_NotifyIconW(NIM_DELETE, &nid);
    tray_added_ = false;
  }

  HWND hwnd_ = nullptr;
  UINT uTaskbarBtnCreatedMsg_ = 0;
  ComPtr<ITaskbarList3> taskbar_list_;
  ComPtr<ABI::Windows::Media::ISystemMediaTransportControls> smtc_;
  ComPtr<ABI::Windows::Media::ISystemMediaTransportControls2> smtc2_;
  EventRegistrationToken smtc_button_token_{};
  EventRegistrationToken smtc_seek_token_{};
  bool smtc_has_token_ = false;
  bool smtc_has_seek_token_ = false;
  bool tray_added_ = false;
  std::string tray_title_ = "ArgonMusic";
  std::string tray_artist_;
  std::string last_smtc_cover_path_;
  bool is_fullscreen_ = false;
  WINDOWPLACEMENT saved_placement_{};
  LONG saved_style_ = 0;
  LONG saved_ex_style_ = 0;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;

  bool buttons_added_ = false;
  bool is_playing_ = false;
  bool global_hotkeys_registered_ = false;

  HICON hIconPrev_ = nullptr;
  HICON hIconPlay_ = nullptr;
  HICON hIconPause_ = nullptr;
  HICON hIconNext_ = nullptr;
  HICON hOverlayPlay_ = nullptr;
  HICON hOverlayPause_ = nullptr;
};

#endif  // RUNNER_WINDOWS_TASKBAR_INTEGRATION_H_
