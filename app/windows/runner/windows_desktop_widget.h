#ifndef RUNNER_WINDOWS_DESKTOP_WIDGET_H_
#define RUNNER_WINDOWS_DESKTOP_WIDGET_H_

#include <windows.h>
#include <windowsx.h>
#include <gdiplus.h>
#include <shlwapi.h>

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>

#include <algorithm>
#include <atomic>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <memory>
#include <string>
#include <thread>
#include <vector>

#include "windows_desktop_stage_painter.h"

// Native Win32 WS_EX_LAYERED + GDI+ desktop widget overlay suite for ArgonMusic.
// Renders up to 3 independent draggable & resizable transparent desktop widgets
// without spawning extra Flutter engines:
//   1. Animated 3-line Synced Live Lyrics (prev / active / next with slide-up ease)
//   2. Rotating Circular Album Cover Vinyl + 360-degree Live Radial Visualizer
//   3. Compact Orbital Now-Playing & Next-Up Hub with quick action buttons
class WindowsDesktopWidget {
 public:
  static WindowsDesktopWidget& Instance() {
    static WindowsDesktopWidget instance;
    return instance;
  }

  void Initialize(flutter::BinaryMessenger* messenger, HWND main_hwnd) {
    main_hwnd_ = main_hwnd;
    if (!gdiplus_started_) {
      Gdiplus::GdiplusStartupInput input;
      if (Gdiplus::GdiplusStartup(&gdiplus_token_, &input, nullptr) == Gdiplus::Ok) {
        gdiplus_started_ = true;
      }
    }

    RegisterWindowClasses();
    // Animation thread is started lazily only when a desktop widget/stage is activated.

    channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
        messenger, "com.argonmusic.app/windows_desktop_widget",
        &flutter::StandardMethodCodec::GetInstance());

    channel_->SetMethodCallHandler(
        [this](const flutter::MethodCall<flutter::EncodableValue>& call,
               std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
          HandleMethodCall(call, std::move(result));
        });
  }

  void Destroy() {
    StopAnimTimer();
    StopLyricsAnimTimer();
    StopAnimThread();
    SetPowerThrottlingOptOut(false);
    DestroyWidgetWindows();
    ResetCachedBitmaps();
    channel_.reset();
    main_hwnd_ = nullptr;
    if (winmm_module_) {
      FreeLibrary(winmm_module_);
      winmm_module_ = nullptr;
      time_begin_period_fn_ = nullptr;
      time_end_period_fn_ = nullptr;
    }
    if (gdiplus_started_) {
      Gdiplus::GdiplusShutdown(gdiplus_token_);
      gdiplus_started_ = false;
      gdiplus_token_ = 0;
    }
  }

  ~WindowsDesktopWidget() { Destroy(); }

 private:
  WindowsDesktopWidget() = default;
  WindowsDesktopWidget(const WindowsDesktopWidget&) = delete;
  WindowsDesktopWidget& operator=(const WindowsDesktopWidget&) = delete;

  static constexpr UINT_PTR kAnimTimerId = 0x5841;
  static constexpr UINT_PTR kLyricsAnimTimerId = 0x5842;
  static constexpr UINT WM_ARGON_ANIM_TICK = WM_APP + 101;
  static constexpr UINT WM_ARGON_LYRICS_TICK = WM_APP + 102;
  static constexpr UINT WM_ARGON_STAGE_TICK = WM_APP + 103;
  static constexpr double kPi = 3.14159265358979323846;

  // Base logical dimensions (multiplied cleanly by per-widget scale factors)
  static constexpr int kBaseLyricsW = 600;
  static constexpr int kBaseLyricsH = 224;
  static constexpr int kBaseVinylSize = 376;
  static constexpr int kBaseHubW = 428;
  static constexpr int kBaseHubH = 172;

  struct LayeredSurface {
    HWND hwnd = nullptr;
    HDC mem_dc = nullptr;
    HBITMAP dib = nullptr;
    HBITMAP old_bmp = nullptr;
    void* bits = nullptr;
    int width = 0;
    int height = 0;
    bool tracking_mouse = false;
    bool dragging = false;
    POINT drag_start_cursor{};
    POINT drag_start_win{};

    void ReleaseDib() {
      if (mem_dc && old_bmp) {
        SelectObject(mem_dc, old_bmp);
        old_bmp = nullptr;
      }
      if (dib) {
        DeleteObject(dib);
        dib = nullptr;
      }
      if (mem_dc) {
        DeleteDC(mem_dc);
        mem_dc = nullptr;
      }
      bits = nullptr;
      width = 0;
      height = 0;
    }

    bool EnsureDib(int w, int h) {
      if (w <= 0 || h <= 0) return false;
      if (mem_dc && dib && width == w && height == h) {
        std::memset(bits, 0, static_cast<size_t>(w) * h * 4);
        return true;
      }
      ReleaseDib();
      HDC screen = GetDC(nullptr);
      mem_dc = CreateCompatibleDC(screen);
      BITMAPINFO bmi{};
      bmi.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
      bmi.bmiHeader.biWidth = w;
      bmi.bmiHeader.biHeight = -h;
      bmi.bmiHeader.biPlanes = 1;
      bmi.bmiHeader.biBitCount = 32;
      bmi.bmiHeader.biCompression = BI_RGB;
      dib = CreateDIBSection(screen, &bmi, DIB_RGB_COLORS, &bits, nullptr, 0);
      ReleaseDC(nullptr, screen);
      if (!mem_dc || !dib || !bits) {
        ReleaseDib();
        return false;
      }
      old_bmp = static_cast<HBITMAP>(SelectObject(mem_dc, dib));
      width = w;
      height = h;
      std::memset(bits, 0, static_cast<size_t>(w) * h * 4);
      return true;
    }
  };

  enum class WindowKind { kLyrics = 0, kVinyl = 1, kHub = 2, kStage = 3 };

  HWND main_hwnd_ = nullptr;
  ULONG_PTR gdiplus_token_ = 0;
  bool gdiplus_started_ = false;
  bool classes_registered_ = false;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;

  LayeredSurface lyrics_surf_;
  LayeredSurface vinyl_surf_;
  LayeredSurface hub_surf_;
  LayeredSurface stage_surf_;

  // Widget configuration state
  bool enabled_ = false;
  bool show_lyrics_ = true;
  bool show_vinyl_ = true;
  bool show_hub_ = true;
  bool always_on_top_ = true;
  bool locked_ = false;
  int target_fps_ = 60;
  bool motion_blur_ = true;
  std::wstring lyrics_font_ = L"Segoe UI";
  bool stage_enabled_ = false;
  std::string stage_style_ = "constellation";
  std::string stage_backdrop_ = "cover_art";
  bool stage_glow_border_ = true;
  float stage_scale_ = 1.30f;
  bool stage_is_layered_ = false;
  float stage_phase_ = 0.0f;
  std::string cached_stage_bg_sig_;
  std::unique_ptr<Gdiplus::Bitmap> stage_bg_cache_bmp_;
  float vinyl_scale_ = 1.25f;
  float lyrics_scale_ = 1.15f;
  float hub_scale_ = 1.05f;
  std::string style_mode_ = "neon_pink";
  uint32_t theme_accent_argb_ = 0xFFEC4899;

  // Saved screen positions (-1 means default position on primary work area)
  int lyrics_x_ = -1, lyrics_y_ = -1;
  int vinyl_x_ = -1, vinyl_y_ = -1;
  int hub_x_ = -1, hub_y_ = -1;

  // Track & playback state
  bool is_playing_ = false;
  std::string track_id_;
  std::wstring track_title_ = L"ArgonMusic";
  std::wstring track_artist_ = L"Ready to play";
  std::wstring next_title_;
  std::wstring next_artist_;
  std::string current_cover_key_;
  std::string next_cover_key_;

  // 3-line animated lyrics state
  std::wstring prev_lyric_line_;
  std::wstring lyric_line_;
  std::wstring next_lyric_line_;
  int lyric_line_index_ = -1;
  bool lyrics_animating_ = false;
  ULONGLONG lyrics_anim_start_ms_ = 0;
  static constexpr ULONGLONG kLyricsAnimDurationMs = 360;

  // Live Desktop Stage state (Constellation / Kinetic Stack / Kinetic Stage on desktop screen)
  int stage_phrase_index_ = -1;
  int stage_active_idx_ = -1;
  int stage_prev_idx_ = -1;
  std::vector<argon_stage::StageWordNode> stage_nodes_;
  std::vector<argon_stage::StageEdge> stage_edges_;
  ULONGLONG stage_anim_start_ms_ = 0;
  bool stage_animating_ = false;
  static constexpr ULONGLONG kStageReticleDurationMs = 230;
  static constexpr ULONGLONG kStagePopDurationMs = 280;

  // Cached decoded GDI+ bitmaps
  std::unique_ptr<Gdiplus::Bitmap> vinyl_disc_bmp_;
  std::unique_ptr<Gdiplus::Bitmap> hub_disc_bmp_;
  std::unique_ptr<Gdiplus::Bitmap> hub_cur_thumb_;
  std::unique_ptr<Gdiplus::Bitmap> hub_next_thumb_;
  std::unique_ptr<Gdiplus::Bitmap> stage_cover_bmp_;

  // Visualizer & rotation state
  static constexpr int kBarCount = 48;
  float target_bars_[kBarCount]{};
  float smooth_bars_[kBarCount]{};
  float beat_energy_ = 0.0f;
  double rotation_deg_ = 0.0;
  ULONGLONG last_tick_ms_ = 0;
  bool timer_active_ = false;
  int hovered_hub_button_ = -1;

  // Dedicated high-resolution non-coalesced ticker + Windows 11 EcoQoS opt-out
  std::thread anim_thread_;
  HANDLE anim_stop_event_ = nullptr;
  HANDLE anim_wake_event_ = nullptr;
  std::atomic<bool> anim_running_{false};
  std::atomic<bool> anim_want_main_{false};
  std::atomic<bool> anim_want_lyrics_{false};
  std::atomic<bool> anim_want_stage_{false};
  std::atomic<int> anim_interval_ms_{16};
  std::atomic<bool> tick_in_flight_{false};
  std::atomic<bool> lyrics_tick_in_flight_{false};
  std::atomic<bool> stage_tick_in_flight_{false};
  std::atomic<HWND> anim_target_hwnd_{nullptr};
  std::atomic<HWND> lyrics_target_hwnd_{nullptr};
  std::atomic<HWND> stage_target_hwnd_{nullptr};
  bool power_throttling_disabled_ = false;
  bool timer_period_active_ = false;
  HMODULE winmm_module_ = nullptr;
  using TimePeriodFn = UINT(WINAPI*)(UINT);
  TimePeriodFn time_begin_period_fn_ = nullptr;
  TimePeriodFn time_end_period_fn_ = nullptr;

  struct ArgonPowerThrottlingState {
    ULONG Version;
    ULONG ControlMask;
    ULONG StateMask;
  };

  void SetPowerThrottlingOptOut(bool opt_out) {
    if (opt_out == power_throttling_disabled_) return;

    // 1. Disable/restore Windows 11 EcoQoS & timer resolution throttling on minimize
    HMODULE k32 = GetModuleHandleW(L"kernel32.dll");
    if (k32) {
      using SetProcInfoFn = BOOL(WINAPI*)(HANDLE, int, LPVOID, DWORD);
      auto fn = reinterpret_cast<SetProcInfoFn>(
          GetProcAddress(k32, "SetProcessInformation"));
      if (fn) {
        ArgonPowerThrottlingState state{};
        state.Version = 1;
        if (opt_out) {
          // PROCESS_POWER_THROTTLING_EXECUTION_SPEED (0x1) |
          // PROCESS_POWER_THROTTLING_IGNORE_TIMER_RESOLUTION (0x4)
          state.ControlMask = 0x1 | 0x4;
          state.StateMask = 0;
        } else {
          state.ControlMask = 0;
          state.StateMask = 0;
        }
        fn(GetCurrentProcess(), 4 /* ProcessPowerThrottling */, &state,
           sizeof(state));
      }
    }

    // 2. Request 1ms OS timer granularity only while desktop widgets are animating
    if (!winmm_module_) {
      winmm_module_ = LoadLibraryW(L"winmm.dll");
      if (winmm_module_) {
        time_begin_period_fn_ = reinterpret_cast<TimePeriodFn>(
            GetProcAddress(winmm_module_, "timeBeginPeriod"));
        time_end_period_fn_ = reinterpret_cast<TimePeriodFn>(
            GetProcAddress(winmm_module_, "timeEndPeriod"));
      }
    }
    if (opt_out && !timer_period_active_ && time_begin_period_fn_) {
      time_begin_period_fn_(1);
      timer_period_active_ = true;
    } else if (!opt_out && timer_period_active_ && time_end_period_fn_) {
      time_end_period_fn_(1);
      timer_period_active_ = false;
    }

    power_throttling_disabled_ = opt_out;
  }

  void EnsureAnimThread() {
    if (anim_running_.load()) return;
    anim_stop_event_ = CreateEventW(nullptr, TRUE, FALSE, nullptr);
    anim_wake_event_ = CreateEventW(nullptr, FALSE, FALSE, nullptr);
    if (!anim_stop_event_ || !anim_wake_event_) return;
    anim_running_.store(true);
    anim_thread_ = std::thread([this]() {
      while (anim_running_.load()) {
        const bool want_main = anim_want_main_.load();
        const bool want_lyrics = anim_want_lyrics_.load();
        const bool want_stage = anim_want_stage_.load();
        if (!want_main && !want_lyrics && !want_stage) {
          HANDLE handles[2] = {anim_stop_event_, anim_wake_event_};
          DWORD w = WaitForMultipleObjects(2, handles, FALSE, INFINITE);
          if (w == WAIT_OBJECT_0 || !anim_running_.load()) break;
          continue;
        }

        const int main_ms = std::clamp(anim_interval_ms_.load(), 16, 100);
        const int interval_ms = (want_lyrics || want_stage) ? 16 : main_ms;
        if (WaitForSingleObject(anim_stop_event_, static_cast<DWORD>(interval_ms)) ==
            WAIT_OBJECT_0) {
          break;
        }
        if (!anim_running_.load()) break;

        if (anim_want_main_.load() && !tick_in_flight_.exchange(true)) {
          HWND target = anim_target_hwnd_.load();
          if (target && IsWindow(target)) {
            if (!PostMessageW(target, WM_ARGON_ANIM_TICK, 0, 0)) {
              tick_in_flight_.store(false);
            }
          } else {
            tick_in_flight_.store(false);
          }
        }
        if (anim_want_lyrics_.load() && !lyrics_tick_in_flight_.exchange(true)) {
          HWND target = lyrics_target_hwnd_.load();
          if (target && IsWindow(target)) {
            if (!PostMessageW(target, WM_ARGON_LYRICS_TICK, 0, 0)) {
              lyrics_tick_in_flight_.store(false);
            }
          } else {
            lyrics_tick_in_flight_.store(false);
          }
        }
        if (anim_want_stage_.load() && !stage_tick_in_flight_.exchange(true)) {
          HWND target = stage_target_hwnd_.load();
          if (target && IsWindow(target)) {
            if (!PostMessageW(target, WM_ARGON_STAGE_TICK, 0, 0)) {
              stage_tick_in_flight_.store(false);
            }
          } else {
            stage_tick_in_flight_.store(false);
          }
        }
      }
    });
  }

  void StopAnimThread() {
    anim_want_main_.store(false);
    anim_want_lyrics_.store(false);
    anim_want_stage_.store(false);
    anim_running_.store(false);
    if (anim_stop_event_) SetEvent(anim_stop_event_);
    if (anim_wake_event_) SetEvent(anim_wake_event_);
    if (anim_thread_.joinable()) {
      anim_thread_.join();
    }
    if (anim_stop_event_) {
      CloseHandle(anim_stop_event_);
      anim_stop_event_ = nullptr;
    }
    if (anim_wake_event_) {
      CloseHandle(anim_wake_event_);
      anim_wake_event_ = nullptr;
    }
  }

  int ScaledLyricsW() const {
    return std::clamp<int>(static_cast<int>(std::round(kBaseLyricsW * lyrics_scale_)), 360, 1280);
  }
  int ScaledLyricsH() const {
    return std::clamp<int>(static_cast<int>(std::round(kBaseLyricsH * lyrics_scale_)), 135, 520);
  }
  int ScaledVinylSize() const {
    return std::clamp<int>(static_cast<int>(std::round(kBaseVinylSize * vinyl_scale_)), 220, 720);
  }
  int ScaledHubW() const {
    return std::clamp<int>(static_cast<int>(std::round(kBaseHubW * hub_scale_)), 280, 760);
  }
  int ScaledHubH() const {
    return std::clamp<int>(static_cast<int>(std::round(kBaseHubH * hub_scale_)), 114, 320);
  }

  static std::wstring Utf8ToWide(const std::string& utf8) {
    if (utf8.empty()) return L"";
    int needed = MultiByteToWideChar(CP_UTF8, 0, utf8.c_str(),
                                     static_cast<int>(utf8.size()), nullptr, 0);
    if (needed <= 0) return L"";
    std::wstring out(static_cast<size_t>(needed), L'\0');
    MultiByteToWideChar(CP_UTF8, 0, utf8.c_str(),
                        static_cast<int>(utf8.size()), out.data(), needed);
    return out;
  }

  void GetAccentColors(Gdiplus::Color* primary, Gdiplus::Color* secondary,
                       Gdiplus::Color* glow) const {
    if (style_mode_ == "neon_pink") {
      *primary = Gdiplus::Color(255, 244, 63, 142);
      *secondary = Gdiplus::Color(255, 168, 85, 247);
      *glow = Gdiplus::Color(255, 236, 72, 153);
    } else if (style_mode_ == "cyan_ice") {
      *primary = Gdiplus::Color(255, 56, 189, 248);
      *secondary = Gdiplus::Color(255, 99, 102, 241);
      *glow = Gdiplus::Color(255, 34, 211, 238);
    } else {
      uint8_t r = static_cast<uint8_t>((theme_accent_argb_ >> 16) & 0xFF);
      uint8_t g = static_cast<uint8_t>((theme_accent_argb_ >> 8) & 0xFF);
      uint8_t b = static_cast<uint8_t>(theme_accent_argb_ & 0xFF);
      int lum = (r * 299 + g * 587 + b * 114) / 1000;
      if (lum < 95) {
        r = static_cast<uint8_t>(std::min(255, r + 90));
        g = static_cast<uint8_t>(std::min(255, g + 90));
        b = static_cast<uint8_t>(std::min(255, b + 90));
      }
      *primary = Gdiplus::Color(255, r, g, b);
      *secondary = Gdiplus::Color(
          255,
          static_cast<uint8_t>(std::min(255, r / 2 + 128)),
          static_cast<uint8_t>(std::max(40, g / 2 + 40)),
          static_cast<uint8_t>(std::min(255, b / 2 + 140)));
      *glow = *primary;
    }
  }

  void RegisterWindowClasses() {
    if (classes_registered_) return;
    HINSTANCE hinst = GetModuleHandleW(nullptr);
    const wchar_t* names[] = {L"ArgonWidgetLyricsWnd", L"ArgonWidgetVinylWnd",
                              L"ArgonWidgetHubWnd", L"ArgonWidgetStageWnd"};
    for (const wchar_t* cls : names) {
      WNDCLASSEXW wc{};
      wc.cbSize = sizeof(WNDCLASSEXW);
      wc.style = CS_HREDRAW | CS_VREDRAW | CS_DBLCLKS;
      wc.lpfnWndProc = StaticWndProc;
      wc.hInstance = hinst;
      wc.hCursor = LoadCursorW(nullptr, IDC_ARROW);
      wc.lpszClassName = cls;
      RegisterClassExW(&wc);
    }
    classes_registered_ = true;
  }

  void ComputeDefaultPositions(RECT& work, int* lx, int* ly, int* vx, int* vy,
                               int* hx, int* hy) const {
    SystemParametersInfoW(SPI_GETWORKAREA, 0, &work, 0);
    int w = work.right - work.left;
    int h = work.bottom - work.top;
    *lx = work.left + 44;
    *ly = work.top + 48;
    *vx = work.left + static_cast<int>(w * 0.56f) - (ScaledVinylSize() / 2);
    *vy = work.top + static_cast<int>(h * 0.50f) - (ScaledVinylSize() / 2);
    *hx = work.left + 28;
    *hy = work.bottom - ScaledHubH() - 22;
  }

  void ApplyZOrderAndClickThrough(HWND hwnd, WindowKind kind) {
    if (!hwnd) return;
    LONG_PTR ex = GetWindowLongPtrW(hwnd, GWL_EXSTYLE);
    bool click_through = locked_ && (kind != WindowKind::kHub);
    if (click_through) {
      ex |= WS_EX_TRANSPARENT;
    } else {
      ex &= ~static_cast<LONG_PTR>(WS_EX_TRANSPARENT);
    }
    SetWindowLongPtrW(hwnd, GWL_EXSTYLE, ex);
    SetWindowPos(hwnd, always_on_top_ ? HWND_TOPMOST : HWND_BOTTOM, 0, 0, 0, 0,
                 SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE | SWP_FRAMECHANGED);
  }

  HWND EnsureSubWindow(LayeredSurface& surf, const wchar_t* cls_name,
                       WindowKind kind, int x, int y, int w, int h) {
    if (surf.hwnd && IsWindow(surf.hwnd)) {
      RECT cur{};
      GetWindowRect(surf.hwnd, &cur);
      if ((cur.right - cur.left) != w || (cur.bottom - cur.top) != h) {
        SetWindowPos(surf.hwnd, nullptr, 0, 0, w, h,
                     SWP_NOMOVE | SWP_NOZORDER | SWP_NOACTIVATE);
      }
      ApplyZOrderAndClickThrough(surf.hwnd, kind);
      return surf.hwnd;
    }
    DWORD ex_style = WS_EX_LAYERED | WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE;
    if (always_on_top_) ex_style |= WS_EX_TOPMOST;
    if (locked_ && kind != WindowKind::kHub) ex_style |= WS_EX_TRANSPARENT;

    HINSTANCE hinst = GetModuleHandleW(nullptr);
    HWND hwnd = CreateWindowExW(
        ex_style, cls_name, L"ArgonMusic Desktop Widget", WS_POPUP, x, y, w, h,
        nullptr, nullptr, hinst,
        reinterpret_cast<LPVOID>(static_cast<intptr_t>(kind)));
    surf.hwnd = hwnd;
    if (hwnd) {
      ShowWindow(hwnd, SW_SHOWNOACTIVATE);
    }
    return hwnd;
  }

  void DestroySubWindow(LayeredSurface& surf) {
    if (surf.hwnd && IsWindow(surf.hwnd)) {
      DestroyWindow(surf.hwnd);
    }
    surf.hwnd = nullptr;
    surf.ReleaseDib();
    surf.dragging = false;
    surf.tracking_mouse = false;
  }

  void DestroyWidgetWindows() {
    StopStageAnim();
    DestroySubWindow(lyrics_surf_);
    DestroySubWindow(vinyl_surf_);
    DestroySubWindow(hub_surf_);
    DestroySubWindow(stage_surf_);
  }

  void StartStageAnim() {
    if (!stage_surf_.hwnd || !IsWindow(stage_surf_.hwnd)) return;
    EnsureAnimThread();
    stage_animating_ = true;
    stage_anim_start_ms_ = GetTickCount64();
    stage_target_hwnd_.store(stage_surf_.hwnd);
    stage_tick_in_flight_.store(false);
    anim_want_stage_.store(true);
    SetPowerThrottlingOptOut(true);
    if (anim_wake_event_) SetEvent(anim_wake_event_);
  }

  void StopStageAnim() {
    stage_animating_ = false;
    anim_want_stage_.store(false);
    stage_target_hwnd_.store(nullptr);
    stage_tick_in_flight_.store(false);
  }

  void GetActiveStageMonitorRect(int& out_x, int& out_y, int& out_w, int& out_h) const {
    HMONITOR mon = MonitorFromPoint(POINT{0, 0}, MONITOR_DEFAULTTOPRIMARY);
    MONITORINFO mi{};
    mi.cbSize = sizeof(mi);
    if (GetMonitorInfoW(mon, &mi)) {
      out_x = mi.rcMonitor.left;
      out_y = mi.rcMonitor.top;
      out_w = mi.rcMonitor.right - mi.rcMonitor.left;
      out_h = mi.rcMonitor.bottom - mi.rcMonitor.top;
      if (out_w > 0 && out_h > 0) return;
    }
    out_x = 0;
    out_y = 0;
    out_w = GetSystemMetrics(SM_CXSCREEN);
    out_h = GetSystemMetrics(SM_CYSCREEN);
  }

  void EnsureStageWindow() {
    int sx = 0, sy = 0, sw = 0, sh = 0;
    GetActiveStageMonitorRect(sx, sy, sw, sh);
    if (sw <= 0 || sh <= 0) return;
    bool want_layered = (stage_backdrop_ == "transparent");
    if (stage_surf_.hwnd && IsWindow(stage_surf_.hwnd)) {
      if (stage_is_layered_ != want_layered) {
        DestroySubWindow(stage_surf_);
      } else {
        SetWindowPos(stage_surf_.hwnd, HWND_BOTTOM, sx, sy, sw, sh, SWP_NOACTIVATE);
        return;
      }
    }
    stage_is_layered_ = want_layered;
    DWORD ex_style = WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE | WS_EX_TRANSPARENT;
    if (want_layered) ex_style |= WS_EX_LAYERED;
    HINSTANCE hinst = GetModuleHandleW(nullptr);
    HWND hwnd = CreateWindowExW(
        ex_style, L"ArgonWidgetStageWnd", L"ArgonMusic Live Desktop Stage",
        WS_POPUP, sx, sy, sw, sh, nullptr, nullptr, hinst,
        reinterpret_cast<LPVOID>(static_cast<intptr_t>(WindowKind::kStage)));
    stage_surf_.hwnd = hwnd;
    if (hwnd) {
      SetWindowPos(hwnd, HWND_BOTTOM, sx, sy, sw, sh, SWP_NOACTIVATE);
      ShowWindow(hwnd, SW_SHOWNOACTIVATE);
    }
  }

  void SyncVisibility() {
    if (stage_enabled_) {
      EnsureStageWindow();
      RenderStage();
      if (is_playing_) StartStageAnim();
    } else {
      StopStageAnim();
      DestroySubWindow(stage_surf_);
    }

    if (!enabled_) {
      StopAnimTimer();
      StopLyricsAnimTimer();
      DestroySubWindow(lyrics_surf_);
      DestroySubWindow(vinyl_surf_);
      DestroySubWindow(hub_surf_);
      return;
    }

    RECT work{};
    int dlx, dly, dvx, dvy, dhx, dhy;
    ComputeDefaultPositions(work, &dlx, &dly, &dvx, &dvy, &dhx, &dhy);

    if (show_lyrics_) {
      int lw = ScaledLyricsW();
      int lh = ScaledLyricsH();
      int x = (lyrics_x_ >= 0) ? ClampX(lyrics_x_, lw, work) : dlx;
      int y = (lyrics_y_ >= 0) ? ClampY(lyrics_y_, lh, work) : dly;
      EnsureSubWindow(lyrics_surf_, L"ArgonWidgetLyricsWnd", WindowKind::kLyrics,
                      x, y, lw, lh);
      RenderLyrics();
    } else {
      StopLyricsAnimTimer();
      DestroySubWindow(lyrics_surf_);
    }

    if (show_vinyl_) {
      int vs = ScaledVinylSize();
      int x = (vinyl_x_ >= 0) ? ClampX(vinyl_x_, vs, work) : dvx;
      int y = (vinyl_y_ >= 0) ? ClampY(vinyl_y_, vs, work) : dvy;
      EnsureSubWindow(vinyl_surf_, L"ArgonWidgetVinylWnd", WindowKind::kVinyl,
                      x, y, vs, vs);
      RenderVinyl();
    } else {
      DestroySubWindow(vinyl_surf_);
    }

    if (show_hub_) {
      int hw = ScaledHubW();
      int hh = ScaledHubH();
      int x = (hub_x_ >= 0) ? ClampX(hub_x_, hw, work) : dhx;
      int y = (hub_y_ >= 0) ? ClampY(hub_y_, hh, work) : dhy;
      EnsureSubWindow(hub_surf_, L"ArgonWidgetHubWnd", WindowKind::kHub, x, y,
                      hw, hh);
      RenderHub();
    } else {
      DestroySubWindow(hub_surf_);
    }

    UpdateAnimTimerState();
  }

  static int ClampX(int x, int w, const RECT& work) {
    return std::max<int>(work.left - w / 2, std::min<int>(x, work.right - 40));
  }

  static int ClampY(int y, int h, const RECT& work) {
    return std::max<int>(work.top, std::min<int>(y, work.bottom - 40));
  }

  void StartAnimTimer() {
    HWND host = vinyl_surf_.hwnd ? vinyl_surf_.hwnd : hub_surf_.hwnd;
    if (!host || !IsWindow(host)) return;
    EnsureAnimThread();
    UINT interval_ms =
        static_cast<UINT>(std::max(16, 1000 / std::clamp(target_fps_, 10, 60)));
    last_tick_ms_ = GetTickCount64();
    anim_interval_ms_.store(static_cast<int>(interval_ms));
    anim_target_hwnd_.store(host);
    tick_in_flight_.store(false);
    anim_want_main_.store(true);
    timer_active_ = true;
    SetPowerThrottlingOptOut(true);
    if (anim_wake_event_) SetEvent(anim_wake_event_);
  }

  void StopAnimTimer() {
    anim_want_main_.store(false);
    anim_target_hwnd_.store(nullptr);
    tick_in_flight_.store(false);
    if (!timer_active_) return;
    if (vinyl_surf_.hwnd && IsWindow(vinyl_surf_.hwnd)) {
      KillTimer(vinyl_surf_.hwnd, kAnimTimerId);
    }
    if (hub_surf_.hwnd && IsWindow(hub_surf_.hwnd)) {
      KillTimer(hub_surf_.hwnd, kAnimTimerId);
    }
    timer_active_ = false;
    SetPowerThrottlingOptOut(false);
  }

  void UpdateAnimTimerState() {
    bool needs_anim = enabled_ && is_playing_ && (show_vinyl_ || show_hub_);
    if (needs_anim) {
      StartAnimTimer();
    } else {
      StopAnimTimer();
      // Keep EcoQoS opt-out active if lyrics widget alone is visible while playing
      if (enabled_ && is_playing_ && show_lyrics_) {
        SetPowerThrottlingOptOut(true);
      }
    }
  }

  void StartLyricsAnim() {
    if (!lyrics_surf_.hwnd || !IsWindow(lyrics_surf_.hwnd)) return;
    EnsureAnimThread();
    lyrics_animating_ = true;
    lyrics_anim_start_ms_ = GetTickCount64();
    lyrics_target_hwnd_.store(lyrics_surf_.hwnd);
    lyrics_tick_in_flight_.store(false);
    anim_want_lyrics_.store(true);
    if (anim_wake_event_) SetEvent(anim_wake_event_);
  }

  void StopLyricsAnimTimer() {
    lyrics_animating_ = false;
    anim_want_lyrics_.store(false);
    lyrics_target_hwnd_.store(nullptr);
    lyrics_tick_in_flight_.store(false);
    if (lyrics_surf_.hwnd && IsWindow(lyrics_surf_.hwnd)) {
      KillTimer(lyrics_surf_.hwnd, kLyricsAnimTimerId);
    }
  }

  void ResetCachedBitmaps() {
    vinyl_disc_bmp_.reset();
    hub_disc_bmp_.reset();
    hub_cur_thumb_.reset();
    hub_next_thumb_.reset();
    stage_cover_bmp_.reset();
    stage_bg_cache_bmp_.reset();
    cached_stage_bg_sig_.clear();
    current_cover_key_.clear();
    next_cover_key_.clear();
  }

  std::unique_ptr<Gdiplus::Bitmap> DecodeBitmapFromBytes(
      const std::vector<uint8_t>& bytes) {
    if (bytes.empty()) return nullptr;
    IStream* stream = SHCreateMemStream(bytes.data(), static_cast<UINT>(bytes.size()));
    if (!stream) return nullptr;
    auto raw = std::unique_ptr<Gdiplus::Bitmap>(Gdiplus::Bitmap::FromStream(stream));
    stream->Release();
    if (!raw || raw->GetLastStatus() != Gdiplus::Ok || raw->GetWidth() == 0) {
      return nullptr;
    }
    return raw;
  }

  std::unique_ptr<Gdiplus::Bitmap> MakeCircularBitmap(Gdiplus::Bitmap* src,
                                                      int size,
                                                      bool vinyl_sheen) {
    if (!src) return nullptr;
    auto dst = std::make_unique<Gdiplus::Bitmap>(size, size, PixelFormat32bppPARGB);
    Gdiplus::Graphics g(dst.get());
    g.SetSmoothingMode(Gdiplus::SmoothingModeHighQuality);
    g.SetInterpolationMode(Gdiplus::InterpolationModeHighQualityBicubic);
    g.Clear(Gdiplus::Color(0, 0, 0, 0));

    Gdiplus::GraphicsPath clip;
    clip.AddEllipse(0, 0, size, size);
    g.SetClip(&clip);

    UINT sw = src->GetWidth();
    UINT sh = src->GetHeight();
    UINT smin = std::min(sw, sh);
    INT sx = static_cast<INT>((sw - smin) / 2);
    INT sy = static_cast<INT>((sh - smin) / 2);
    g.DrawImage(src, Gdiplus::Rect(0, 0, size, size), sx, sy,
                static_cast<INT>(smin), static_cast<INT>(smin), Gdiplus::UnitPixel);

    if (vinyl_sheen) {
      Gdiplus::Pen groove(Gdiplus::Color(26, 255, 255, 255), 1.0f);
      g.DrawEllipse(&groove, size * 0.14f, size * 0.14f, size * 0.72f, size * 0.72f);
      g.DrawEllipse(&groove, size * 0.28f, size * 0.28f, size * 0.44f, size * 0.44f);
    }
    return dst;
  }

  std::unique_ptr<Gdiplus::Bitmap> MakeRoundedThumbBitmap(Gdiplus::Bitmap* src,
                                                          int size,
                                                          float radius) {
    if (!src) return nullptr;
    auto dst = std::make_unique<Gdiplus::Bitmap>(size, size, PixelFormat32bppPARGB);
    Gdiplus::Graphics g(dst.get());
    g.SetSmoothingMode(Gdiplus::SmoothingModeHighQuality);
    g.SetInterpolationMode(Gdiplus::InterpolationModeHighQualityBicubic);
    g.Clear(Gdiplus::Color(0, 0, 0, 0));

    Gdiplus::GraphicsPath path;
    AddRoundRect(&path, 0.0f, 0.0f, static_cast<float>(size),
                 static_cast<float>(size), radius);
    g.SetClip(&path);

    UINT sw = src->GetWidth();
    UINT sh = src->GetHeight();
    UINT smin = std::min(sw, sh);
    INT sx = static_cast<INT>((sw - smin) / 2);
    INT sy = static_cast<INT>((sh - smin) / 2);
    g.DrawImage(src, Gdiplus::Rect(0, 0, size, size), sx, sy,
                static_cast<INT>(smin), static_cast<INT>(smin), Gdiplus::UnitPixel);
    return dst;
  }

  static void AddRoundRect(Gdiplus::GraphicsPath* path, float x, float y,
                           float w, float h, float r) {
    float d = r * 2.0f;
    path->AddArc(x, y, d, d, 180.0f, 90.0f);
    path->AddArc(x + w - d, y, d, d, 270.0f, 90.0f);
    path->AddArc(x + w - d, y + h - d, d, d, 0.0f, 90.0f);
    path->AddArc(x, y + h - d, d, d, 90.0f, 90.0f);
    path->CloseFigure();
  }

  void CommitLayeredWindow(LayeredSurface& surf) {
    if (!surf.hwnd || !IsWindow(surf.hwnd) || !surf.mem_dc) return;
    RECT rc{};
    GetWindowRect(surf.hwnd, &rc);
    POINT dst_pt{rc.left, rc.top};
    SIZE size{surf.width, surf.height};
    POINT src_pt{0, 0};
    BLENDFUNCTION bf{};
    bf.BlendOp = AC_SRC_OVER;
    bf.BlendFlags = 0;
    bf.SourceConstantAlpha = 255;
    bf.AlphaFormat = AC_SRC_ALPHA;
    UpdateLayeredWindow(surf.hwnd, nullptr, &dst_pt, &size, surf.mem_dc, &src_pt,
                        0, &bf, ULW_ALPHA);
  }

  static void DrawShadowedText(Gdiplus::Graphics& g, const std::wstring& txt,
                               const Gdiplus::Font& font,
                               const Gdiplus::RectF& rect,
                               const Gdiplus::StringFormat& fmt,
                               BYTE text_alpha, BYTE shadow_base_alpha) {
    if (txt.empty() || text_alpha == 0) return;
    for (int pass = 0; pass < 3; ++pass) {
      float off = static_cast<float>(pass + 1) * 1.15f;
      int sa = std::max(8, (static_cast<int>(shadow_base_alpha) * text_alpha) / 255 - pass * 16);
      Gdiplus::SolidBrush sb(Gdiplus::Color(static_cast<BYTE>(sa), 0, 0, 0));
      Gdiplus::RectF sr(rect.X + off * 0.7f, rect.Y + off, rect.Width, rect.Height);
      g.DrawString(txt.c_str(), -1, &font, sr, &fmt, &sb);
    }
    Gdiplus::SolidBrush wb(Gdiplus::Color(text_alpha, 248, 251, 255));
    g.DrawString(txt.c_str(), -1, &font, rect, &fmt, &wb);
  }

  void RenderLyrics() {
    if (!gdiplus_started_ || !lyrics_surf_.hwnd || !IsWindow(lyrics_surf_.hwnd)) return;
    int w = ScaledLyricsW();
    int h = ScaledLyricsH();
    if (!lyrics_surf_.EnsureDib(w, h)) return;

    float t = 1.0f;
    if (lyrics_animating_) {
      ULONGLONG elapsed = GetTickCount64() - lyrics_anim_start_ms_;
      float raw_t = static_cast<float>(elapsed) / static_cast<float>(kLyricsAnimDurationMs);
      if (raw_t >= 1.0f) {
        t = 1.0f;
        StopLyricsAnimTimer();
      } else {
        float inv = 1.0f - std::clamp(raw_t, 0.0f, 1.0f);
        t = 1.0f - inv * inv * inv;  // EaseOutCubic
      }
    }

    Gdiplus::Graphics g(lyrics_surf_.mem_dc);
    g.SetSmoothingMode(Gdiplus::SmoothingModeHighQuality);
    g.SetTextRenderingHint(Gdiplus::TextRenderingHintAntiAliasGridFit);
    g.ScaleTransform(lyrics_scale_, lyrics_scale_);

    std::wstring prev_txt = prev_lyric_line_;
    std::wstring cur_txt = lyric_line_;
    std::wstring next_txt = next_lyric_line_;
    for (wchar_t& ch : cur_txt) {
      ch = static_cast<wchar_t>(towupper(ch));
    }

    auto ff = argon_stage::CreateSafeFontFamily(lyrics_font_);
    Gdiplus::StringFormat fmt;
    fmt.SetAlignment(Gdiplus::StringAlignmentNear);
    fmt.SetLineAlignment(Gdiplus::StringAlignmentNear);
    fmt.SetTrimming(Gdiplus::StringTrimmingEllipsisWord);

    Gdiplus::StringFormat single_fmt;
    single_fmt.SetAlignment(Gdiplus::StringAlignmentNear);
    single_fmt.SetLineAlignment(Gdiplus::StringAlignmentNear);
    single_fmt.SetTrimming(Gdiplus::StringTrimmingEllipsisCharacter);
    single_fmt.SetFormatFlags(Gdiplus::StringFormatFlagsNoWrap);

    const float pad_x = 16.0f;
    const float box_w = static_cast<float>(kBaseLyricsW) - 32.0f;
    const float vel_blur = (motion_blur_ && lyrics_animating_ && t < 0.94f)
                               ? (1.0f - t)
                               : 0.0f;

    auto draw_blurred_line = [&](const std::wstring& txt, const Gdiplus::Font& f,
                                 const Gdiplus::RectF& r,
                                 const Gdiplus::StringFormat& sf,
                                 BYTE alpha, BYTE shadow_a) {
      if (vel_blur > 0.06f) {
        for (int pass = 3; pass >= 1; --pass) {
          BYTE ga = static_cast<BYTE>(
              std::clamp<int>(static_cast<int>(alpha * 0.20f * vel_blur / pass), 4, 90));
          Gdiplus::SolidBrush gb(Gdiplus::Color(ga, 248, 251, 255));
          Gdiplus::RectF gr = r;
          gr.Y += pass * 5.2f * vel_blur;
          g.DrawString(txt.c_str(), -1, &f, gr, &sf, &gb);
        }
      }
      DrawShadowedText(g, txt, f, r, sf, alpha, shadow_a);
    };

    // 1. Previous line (top, softly faded, gently drifts up)
    if (!prev_txt.empty()) {
      Gdiplus::Font prev_font(ff.get(), 19.0f, Gdiplus::FontStyleBold, Gdiplus::UnitPixel);
      float prev_y = 12.0f + (1.0f - t) * 20.0f;
      BYTE prev_alpha = static_cast<BYTE>(135.0f - t * 22.0f);
      draw_blurred_line(prev_txt, prev_font,
                        Gdiplus::RectF(pad_x, prev_y, box_w, 30.0f), single_fmt,
                        prev_alpha, 95);
    }

    // 2. Main Active Line (middle, huge bold white display, slides up & brightens cleanly)
    float active_bottom_y = 126.0f;
    if (!cur_txt.empty()) {
      float main_size = cur_txt.size() > 48 ? 24.0f : (cur_txt.size() > 30 ? 30.0f : 36.0f);
      float anim_scale = 0.92f + 0.08f * t;
      Gdiplus::Font cur_font(ff.get(), main_size * anim_scale, Gdiplus::FontStyleBold,
                             Gdiplus::UnitPixel);
      float cur_y = 46.0f + (1.0f - t) * 22.0f;
      BYTE cur_alpha = static_cast<BYTE>(160 + static_cast<int>(92 * t));
      Gdiplus::RectF cur_box(pad_x, cur_y, box_w, 96.0f);
      draw_blurred_line(cur_txt, cur_font, cur_box, fmt, cur_alpha, 130);

      // Measure actual wrapped height so next line sits cleanly below multi-line lyrics
      Gdiplus::RectF measured;
      g.MeasureString(cur_txt.c_str(), -1, &cur_font,
                      Gdiplus::RectF(0, 0, box_w, 96.0f), &fmt, &measured);
      active_bottom_y = std::clamp(cur_y + measured.Height + 8.0f, 88.0f, 168.0f);
    }

    // 3. Next line (below active line, rises up cleanly into waiting slot)
    if (!next_txt.empty()) {
      Gdiplus::Font next_font(ff.get(), 20.0f, Gdiplus::FontStyleBold, Gdiplus::UnitPixel);
      float next_y = active_bottom_y + (1.0f - t) * 18.0f;
      BYTE next_alpha = static_cast<BYTE>(85 + static_cast<int>(65 * t));
      draw_blurred_line(next_txt, next_font,
                        Gdiplus::RectF(pad_x, next_y, box_w, 34.0f), single_fmt,
                        next_alpha, 100);
    }

    CommitLayeredWindow(lyrics_surf_);
  }

  std::unique_ptr<Gdiplus::Bitmap> MakeStageCoverBitmap(Gdiplus::Bitmap* src,
                                                        int dst_w, int dst_h) {
    if (!src || dst_w <= 0 || dst_h <= 0) return nullptr;
    auto dst = std::make_unique<Gdiplus::Bitmap>(dst_w, dst_h, PixelFormat32bppPARGB);
    Gdiplus::Graphics g(dst.get());
    g.SetInterpolationMode(Gdiplus::InterpolationModeHighQualityBicubic);
    g.SetSmoothingMode(Gdiplus::SmoothingModeHighQuality);

    float sw = static_cast<float>(src->GetWidth());
    float sh = static_cast<float>(src->GetHeight());
    float scale = std::max(dst_w / sw, dst_h / sh);
    float draw_w = sw * scale;
    float draw_h = sh * scale;
    float dx = (dst_w - draw_w) * 0.5f;
    float dy = (dst_h - draw_h) * 0.5f;
    g.DrawImage(src, Gdiplus::RectF(dx, dy, draw_w, draw_h));

    // Cinematic dark vignette overlay so kinetic lyrics stay crisp
    Gdiplus::SolidBrush scrim(Gdiplus::Color(120, 0, 0, 0));
    g.FillRectangle(&scrim, 0, 0, dst_w, dst_h);
    return dst;
  }

  void EnsureStageBgCache(int sw, int sh, const argon_stage::StagePalette& pal) {
    std::string sig = stage_backdrop_ + "|" + current_cover_key_ + "|" +
                      std::to_string(sw) + "x" + std::to_string(sh) + "|" +
                      std::to_string(stage_cover_bmp_ ? 1 : 0);
    if (sig == cached_stage_bg_sig_ && stage_bg_cache_bmp_) return;
    cached_stage_bg_sig_ = sig;
    stage_bg_cache_bmp_ = std::make_unique<Gdiplus::Bitmap>(sw, sh, PixelFormat32bppPARGB);
    Gdiplus::Graphics bg_g(stage_bg_cache_bmp_.get());
    bg_g.SetCompositingMode(Gdiplus::CompositingModeSourceCopy);
    if (pal.uses_cover_art && stage_cover_bmp_) {
      bg_g.DrawImage(stage_cover_bmp_.get(), Gdiplus::Rect(0, 0, sw, sh));
    } else if (stage_backdrop_ == "black" || stage_backdrop_ == "white") {
      Gdiplus::SolidBrush bg(pal.deep_base);
      bg_g.FillRectangle(&bg, 0, 0, sw, sh);
    } else {
      Gdiplus::LinearGradientBrush bg(
          Gdiplus::PointF(0, 0),
          Gdiplus::PointF(static_cast<float>(sw), static_cast<float>(sh)),
          pal.deep_base, pal.mid_silk);
      bg_g.FillRectangle(&bg, 0, 0, sw, sh);
    }
  }

  void RenderStage() {
    if (!gdiplus_started_ || !stage_enabled_ || !stage_surf_.hwnd ||
        !IsWindow(stage_surf_.hwnd)) {
      return;
    }
    int sx = 0, sy = 0, sw = 0, sh = 0;
    GetActiveStageMonitorRect(sx, sy, sw, sh);
    if (sw <= 0 || sh <= 0) return;
    if (!stage_surf_.EnsureDib(sw, sh)) return;

    float reticle_t = 1.0f;
    float pop_t = 1.0f;
    if (stage_animating_) {
      ULONGLONG elapsed = GetTickCount64() - stage_anim_start_ms_;
      reticle_t = std::clamp(
          static_cast<float>(elapsed) / static_cast<float>(kStageReticleDurationMs),
          0.0f, 1.0f);
      pop_t = std::clamp(
          static_cast<float>(elapsed) / static_cast<float>(kStagePopDurationMs),
          0.0f, 1.0f);
      stage_phase_ += 0.032f;
      if (stage_phase_ > 628.0f) stage_phase_ = 0.0f;
      if (!is_playing_ && reticle_t >= 1.0f && pop_t >= 1.0f) {
        StopStageAnim();
      }
    }

    Gdiplus::Graphics g(stage_surf_.mem_dc);
    g.SetSmoothingMode(Gdiplus::SmoothingModeAntiAlias);
    g.SetCompositingQuality(Gdiplus::CompositingQualityHighSpeed);
    g.SetTextRenderingHint(Gdiplus::TextRenderingHintAntiAliasGridFit);

    auto pal = argon_stage::ResolveStagePalette(stage_backdrop_, theme_accent_argb_);
    float fw = static_cast<float>(sw);
    float fh = static_cast<float>(sh);

    // 1. Pre-cached Backdrop (zero per-frame gradient recomputation -> 60fps!)
    if (!pal.transparent) {
      EnsureStageBgCache(sw, sh, pal);
      if (stage_bg_cache_bmp_) {
        g.SetCompositingMode(Gdiplus::CompositingModeSourceCopy);
        g.DrawImage(stage_bg_cache_bmp_.get(), 0, 0, sw, sh);
        g.SetCompositingMode(Gdiplus::CompositingModeSourceOver);
      }
    }

    // 2. Clock Header
    argon_stage::DrawStageClockHeader(g, fw, pal);

    // 3. Active Kinetic / Constellation Lyric Stage (scaled by stage_scale_)
    if (!stage_nodes_.empty() && stage_active_idx_ >= 0) {
      if (stage_style_ == "kinetic_stack") {
        argon_stage::PaintDesktopKineticStack(
            g, fw, fh, pal, stage_nodes_, stage_active_idx_, pop_t,
            motion_blur_, lyrics_font_, stage_scale_);
      } else if (stage_style_ == "kinetic_stage") {
        argon_stage::PaintDesktopKineticStage(
            g, fw, fh, pal, stage_phrase_index_, stage_nodes_,
            stage_active_idx_, stage_prev_idx_, reticle_t, pop_t,
            motion_blur_, beat_energy_, lyrics_font_, stage_scale_);
      } else if (stage_style_ == "kinetic_echo") {
        argon_stage::PaintDesktopEchoWave(
            g, fw, fh, pal, stage_nodes_, stage_active_idx_, pop_t,
            motion_blur_, beat_energy_, stage_phase_, lyrics_font_, stage_scale_);
      } else if (stage_style_ == "kinetic_prism" || stage_style_ == "kinetic_eclipse") {
        argon_stage::PaintDesktopChromaticDrift(
            g, fw, fh, pal, stage_nodes_, stage_active_idx_, pop_t,
            motion_blur_, beat_energy_, stage_phase_, lyrics_font_, stage_scale_);
      } else if (stage_style_ == "kinetic_neon") {
        argon_stage::PaintDesktopNeonVerse(
            g, fw, fh, pal, stage_nodes_, stage_active_idx_, pop_t,
            motion_blur_, beat_energy_, stage_phase_, lyrics_font_, stage_scale_);
      } else if (stage_style_ == "kinetic_timepiece") {
        argon_stage::PaintDesktopTimepiece(
            g, fw, fh, pal, stage_nodes_, stage_active_idx_, pop_t,
            motion_blur_, beat_energy_, stage_phase_, lyrics_font_, stage_scale_);
      } else if (stage_style_ == "kinetic_pulse" || stage_style_ == "ambient_studio") {
        argon_stage::PaintDesktopKineticStack(
            g, fw, fh, pal, stage_nodes_, stage_active_idx_, pop_t,
            motion_blur_, lyrics_font_, stage_scale_);
      } else {
        argon_stage::PaintDesktopConstellation(
            g, fw, fh, pal, stage_nodes_, stage_edges_, stage_active_idx_,
            stage_prev_idx_, reticle_t, pop_t, motion_blur_, lyrics_font_,
            stage_scale_);
      }
    } else if (!track_title_.empty()) {
      auto ff = argon_stage::CreateSafeFontFamily(lyrics_font_);
      Gdiplus::Font tf(ff.get(), 36.0f * stage_scale_, Gdiplus::FontStyleBold, Gdiplus::UnitPixel);
      Gdiplus::Font af(ff.get(), 18.0f * stage_scale_, Gdiplus::FontStyleRegular, Gdiplus::UnitPixel);
      Gdiplus::StringFormat cf;
      cf.SetAlignment(Gdiplus::StringAlignmentCenter);
      Gdiplus::SolidBrush tb(Gdiplus::Color(225, pal.ink.GetR(), pal.ink.GetG(), pal.ink.GetB()));
      Gdiplus::SolidBrush ab(Gdiplus::Color(165, pal.ink.GetR(), pal.ink.GetG(), pal.ink.GetB()));
      g.DrawString(track_title_.c_str(), -1, &tf, Gdiplus::RectF(80.0f, fh * 0.48f, fw - 160.0f, 80.0f), &cf, &tb);
      g.DrawString(track_artist_.c_str(), -1, &af, Gdiplus::RectF(80.0f, fh * 0.56f, fw - 160.0f, 44.0f), &cf, &ab);
    }

    // 4. Glowing Perimeter Bezel Light
    if (stage_glow_border_) {
      argon_stage::DrawStagePerimeterGlow(
          g, fw, fh, pal, is_playing_ ? (0.60f + beat_energy_ * 0.40f) : 0.45f);
    }

    // Fast 60fps BitBlt for opaque backdrops; UpdateLayeredWindow only for transparent wallpaper overlay
    if (stage_is_layered_) {
      CommitLayeredWindow(stage_surf_);
    } else {
      HDC wnd_dc = GetDC(stage_surf_.hwnd);
      if (wnd_dc) {
        BitBlt(wnd_dc, 0, 0, sw, sh, stage_surf_.mem_dc, 0, 0, SRCCOPY);
        ReleaseDC(stage_surf_.hwnd, wnd_dc);
      }
    }
  }

  void DrawPlaceholderDisc(Gdiplus::Graphics& g, float cx, float cy, float r,
                           Gdiplus::Color primary, Gdiplus::Color secondary) {
    Gdiplus::GraphicsPath disc_path;
    disc_path.AddEllipse(cx - r, cy - r, r * 2.0f, r * 2.0f);
    Gdiplus::LinearGradientBrush bg(
        Gdiplus::PointF(cx - r, cy - r), Gdiplus::PointF(cx + r, cy + r),
        Gdiplus::Color(255, 28, 28, 38), Gdiplus::Color(255, 14, 14, 22));
    g.FillPath(&bg, &disc_path);

    Gdiplus::Pen groove1(Gdiplus::Color(55, primary.GetR(), primary.GetG(), primary.GetB()), 1.5f);
    g.DrawEllipse(&groove1, cx - r * 0.72f, cy - r * 0.72f, r * 1.44f, r * 1.44f);
    Gdiplus::Pen groove2(Gdiplus::Color(45, secondary.GetR(), secondary.GetG(), secondary.GetB()), 1.2f);
    g.DrawEllipse(&groove2, cx - r * 0.45f, cy - r * 0.45f, r * 0.90f, r * 0.90f);

    Gdiplus::SolidBrush center_dot(Gdiplus::Color(220, 240, 240, 248));
    g.FillEllipse(&center_dot, cx - 6.0f, cy - 6.0f, 12.0f, 12.0f);
  }

  void DrawRotatedDiscBitmap(Gdiplus::Graphics& g, Gdiplus::Bitmap* bmp,
                             float cx, float cy, float radius,
                             double angle_deg, Gdiplus::Color primary,
                             Gdiplus::Color secondary) {
    if (!bmp) {
      DrawPlaceholderDisc(g, cx, cy, radius, primary, secondary);
      return;
    }
    Gdiplus::GraphicsState state = g.Save();
    g.SetInterpolationMode(Gdiplus::InterpolationModeBilinear);
    g.TranslateTransform(cx, cy);
    g.RotateTransform(static_cast<Gdiplus::REAL>(angle_deg));
    g.DrawImage(bmp, Gdiplus::RectF(-radius, -radius, radius * 2.0f, radius * 2.0f),
                0.0f, 0.0f, static_cast<Gdiplus::REAL>(bmp->GetWidth()),
                static_cast<Gdiplus::REAL>(bmp->GetHeight()), Gdiplus::UnitPixel);
    g.Restore(state);
  }

  void RenderVinyl() {
    if (!gdiplus_started_ || !vinyl_surf_.hwnd || !IsWindow(vinyl_surf_.hwnd)) return;
    int vs = ScaledVinylSize();
    if (!vinyl_surf_.EnsureDib(vs, vs)) return;

    Gdiplus::Graphics g(vinyl_surf_.mem_dc);
    g.SetSmoothingMode(Gdiplus::SmoothingModeAntiAlias);
    g.ScaleTransform(vinyl_scale_, vinyl_scale_);

    Gdiplus::Color primary, secondary, glow;
    GetAccentColors(&primary, &secondary, &glow);

    const float cx = kBaseVinylSize * 0.5f;
    const float cy = kBaseVinylSize * 0.5f;
    const float disc_r = 92.0f;
    const float bar_base_r = disc_r + 6.0f;
    const float max_bar_len = 78.0f;

    // 1. Soft radial bloom halo behind visualizer ring
    {
      float aura_r = disc_r + 88.0f + beat_energy_ * 14.0f;
      Gdiplus::GraphicsPath aura_path;
      aura_path.AddEllipse(cx - aura_r, cy - aura_r, aura_r * 2.0f, aura_r * 2.0f);
      Gdiplus::PathGradientBrush pgb(&aura_path);
      pgb.SetCenterPoint(Gdiplus::PointF(cx, cy));
      pgb.SetCenterColor(Gdiplus::Color(
          static_cast<BYTE>(std::clamp(58 + static_cast<int>(beat_energy_ * 60), 42, 125)),
          glow.GetR(), glow.GetG(), glow.GetB()));
      Gdiplus::Color surr(0, glow.GetR(), glow.GetG(), glow.GetB());
      int count = 1;
      pgb.SetSurroundColors(&surr, &count);
      g.FillPath(&pgb, &aura_path);
    }

    // 2. Dense 360-degree radial audio-reactive bars matching screenshot
    for (int i = 0; i < kBarCount; ++i) {
      double theta = (static_cast<double>(i) / kBarCount) * (2.0 * kPi) - (kPi * 0.5);
      float cos_t = static_cast<float>(std::cos(theta));
      float sin_t = static_cast<float>(std::sin(theta));
      float mag = std::clamp(smooth_bars_[i], 0.0f, 1.0f);
      float len = is_playing_ ? (6.5f + mag * max_bar_len) : 4.5f;

      float x1 = cx + cos_t * bar_base_r;
      float y1 = cy + sin_t * bar_base_r;
      float x2 = cx + cos_t * (bar_base_r + len);
      float y2 = cy + sin_t * (bar_base_r + len);

      float blend = (std::sin(static_cast<float>(theta) * 2.0f) + 1.0f) * 0.5f;
      BYTE rr = static_cast<BYTE>(primary.GetR() * (1.0f - blend) + secondary.GetR() * blend);
      BYTE gg = static_cast<BYTE>(primary.GetG() * (1.0f - blend) + secondary.GetG() * blend);
      BYTE bb = static_cast<BYTE>(primary.GetB() * (1.0f - blend) + secondary.GetB() * blend);
      BYTE aa = static_cast<BYTE>(std::clamp(175 + static_cast<int>(mag * 80), 155, 252));

      if (motion_blur_ && is_playing_ && mag > 0.08f) {
        Gdiplus::Pen blur_pen(Gdiplus::Color(static_cast<BYTE>(aa * 0.28f), rr, gg, bb), 11.0f);
        blur_pen.SetStartCap(Gdiplus::LineCapRound);
        blur_pen.SetEndCap(Gdiplus::LineCapRound);
        g.DrawLine(&blur_pen, x1, y1, x2, y2);
      }

      Gdiplus::Pen bar_pen(Gdiplus::Color(aa, rr, gg, bb), 6.2f);
      bar_pen.SetStartCap(Gdiplus::LineCapRound);
      bar_pen.SetEndCap(Gdiplus::LineCapRound);
      g.DrawLine(&bar_pen, x1, y1, x2, y2);
    }

    // 3. Outer glowing neon ring
    {
      Gdiplus::Pen outer_halo(
          Gdiplus::Color(110, glow.GetR(), glow.GetG(), glow.GetB()), 7.5f);
      g.DrawEllipse(&outer_halo, cx - disc_r - 2.0f, cy - disc_r - 2.0f,
                    (disc_r + 2.0f) * 2.0f, (disc_r + 2.0f) * 2.0f);
      Gdiplus::Pen crisp_ring(Gdiplus::Color(242, 255, 224, 242), 2.5f);
      g.DrawEllipse(&crisp_ring, cx - disc_r - 1.5f, cy - disc_r - 1.5f,
                    (disc_r + 1.5f) * 2.0f, (disc_r + 1.5f) * 2.0f);
    }

    // 4. Rotating circular album cover (with subtle rotational motion blur when enabled)
    if (motion_blur_ && is_playing_ && vinyl_disc_bmp_) {
      Gdiplus::ImageAttributes ia;
      Gdiplus::ColorMatrix cm = {{{1, 0, 0, 0, 0},
                                  {0, 1, 0, 0, 0},
                                  {0, 0, 1, 0, 0},
                                  {0, 0, 0, 0.26f, 0},
                                  {0, 0, 0, 0, 1}}};
      ia.SetColorMatrix(&cm);
      Gdiplus::GraphicsState st = g.Save();
      g.TranslateTransform(cx, cy);
      g.RotateTransform(static_cast<Gdiplus::REAL>(rotation_deg_ - 2.4));
      g.DrawImage(vinyl_disc_bmp_.get(),
                  Gdiplus::RectF(-(disc_r - 1.5f), -(disc_r - 1.5f),
                                 (disc_r - 1.5f) * 2.0f, (disc_r - 1.5f) * 2.0f),
                  0.0f, 0.0f, static_cast<Gdiplus::REAL>(vinyl_disc_bmp_->GetWidth()),
                  static_cast<Gdiplus::REAL>(vinyl_disc_bmp_->GetHeight()),
                  Gdiplus::UnitPixel, &ia);
      g.Restore(st);
    }
    DrawRotatedDiscBitmap(g, vinyl_disc_bmp_.get(), cx, cy, disc_r - 1.5f,
                          rotation_deg_, primary, secondary);

    CommitLayeredWindow(vinyl_surf_);
  }

  static Gdiplus::RectF HubButtonRect(int index) {
    const float start_x = 176.0f;
    const float y = 14.0f;
    const float w = 34.0f;
    const float h = 28.0f;
    const float gap = 6.0f;
    return Gdiplus::RectF(start_x + index * (w + gap), y, w, h);
  }

  static Gdiplus::RectF HubDiscRect() {
    return Gdiplus::RectF(14.0f, 16.0f, 140.0f, 140.0f);
  }

  static Gdiplus::RectF HubCurrentRowRect() {
    return Gdiplus::RectF(168.0f, 60.0f, 246.0f, 44.0f);
  }

  static Gdiplus::RectF HubNextRowRect() {
    return Gdiplus::RectF(168.0f, 110.0f, 246.0f, 44.0f);
  }

  void DrawHubButtons(Gdiplus::Graphics& g, Gdiplus::Color primary) {
    Gdiplus::Color icon_col(242, 248, 250, 255);
    for (int i = 0; i < 4; ++i) {
      Gdiplus::RectF r = HubButtonRect(i);
      bool hovered = (hovered_hub_button_ == i);
      bool active = (i == 2 && locked_);

      Gdiplus::GraphicsPath p;
      AddRoundRect(&p, r.X, r.Y, r.Width, r.Height, 8.0f);
      Gdiplus::SolidBrush fill(active
                                   ? Gdiplus::Color(195, primary.GetR(), primary.GetG(), primary.GetB())
                                   : Gdiplus::Color(hovered ? 185 : 145, 32, 32, 42));
      g.FillPath(&fill, &p);

      Gdiplus::Pen border(hovered ? Gdiplus::Color(200, 255, 255, 255)
                                  : Gdiplus::Color(92, 255, 255, 255),
                          1.0f);
      g.DrawPath(&border, &p);

      float cx = r.X + r.Width * 0.5f;
      float cy = r.Y + r.Height * 0.5f;
      Gdiplus::Pen pen(icon_col, 1.5f);
      pen.SetStartCap(Gdiplus::LineCapRound);
      pen.SetEndCap(Gdiplus::LineCapRound);

      if (i == 0) {
        g.DrawArc(&pen, cx - 5.0f, cy - 5.0f, 10.0f, 10.0f, 25.0f, 140.0f);
        g.DrawArc(&pen, cx - 5.0f, cy - 5.0f, 10.0f, 10.0f, 205.0f, 140.0f);
        g.DrawLine(&pen, cx + 4.5f, cy - 2.5f, cx + 5.8f, cy + 0.5f);
        g.DrawLine(&pen, cx - 4.5f, cy + 2.5f, cx - 5.8f, cy - 0.5f);
      } else if (i == 1) {
        Gdiplus::SolidBrush dot(icon_col);
        g.FillEllipse(&dot, cx - 2.3f, cy - 2.3f, 4.6f, 4.6f);
        for (int k = 0; k < 8; ++k) {
          double a = k * (kPi / 4.0);
          float x1 = cx + static_cast<float>(std::cos(a)) * 4.2f;
          float y1 = cy + static_cast<float>(std::sin(a)) * 4.2f;
          float x2 = cx + static_cast<float>(std::cos(a)) * 6.5f;
          float y2 = cy + static_cast<float>(std::sin(a)) * 6.5f;
          g.DrawLine(&pen, x1, y1, x2, y2);
        }
      } else if (i == 2) {
        if (locked_) {
          g.DrawArc(&pen, cx - 3.5f, cy - 6.5f, 7.0f, 6.5f, 180.0f, 180.0f);
        } else {
          g.DrawArc(&pen, cx - 3.5f, cy - 6.5f, 7.0f, 6.5f, 195.0f, 130.0f);
        }
        Gdiplus::SolidBrush body(icon_col);
        Gdiplus::GraphicsPath lock_box;
        AddRoundRect(&lock_box, cx - 4.8f, cy - 1.5f, 9.6f, 7.0f, 2.0f);
        g.FillPath(&body, &lock_box);
      } else {
        g.DrawLine(&pen, cx - 4.2f, cy - 4.2f, cx + 4.2f, cy + 4.2f);
        g.DrawLine(&pen, cx + 4.2f, cy - 4.2f, cx - 4.2f, cy + 4.2f);
      }
    }
  }

  void RenderHub() {
    if (!gdiplus_started_ || !hub_surf_.hwnd || !IsWindow(hub_surf_.hwnd)) return;
    int hw = ScaledHubW();
    int hh = ScaledHubH();
    if (!hub_surf_.EnsureDib(hw, hh)) return;

    Gdiplus::Graphics g(hub_surf_.mem_dc);
    g.SetSmoothingMode(Gdiplus::SmoothingModeAntiAlias);
    g.SetTextRenderingHint(Gdiplus::TextRenderingHintAntiAliasGridFit);
    g.ScaleTransform(hub_scale_, hub_scale_);

    Gdiplus::Color primary, secondary, glow;
    GetAccentColors(&primary, &secondary, &glow);

    // 1. Borderless soft oval ambient shadow solely behind right text rows for seamless floating look
    {
      Gdiplus::GraphicsPath soft_plume;
      soft_plume.AddEllipse(136.0f, 40.0f, 290.0f, 124.0f);
      Gdiplus::PathGradientBrush plume_brush(&soft_plume);
      plume_brush.SetCenterPoint(Gdiplus::PointF(285.0f, 102.0f));
      plume_brush.SetCenterColor(Gdiplus::Color(115, 8, 8, 14));
      Gdiplus::Color surr(0, 8, 8, 14);
      int count = 1;
      plume_brush.SetSurroundColors(&surr, &count);
      g.FillPath(&plume_brush, &soft_plume);
    }

    // 2. Orbital Glowing Ring + Rotating Circular Cover Art (left side)
    const float cx = 84.0f;
    const float cy = 86.0f;
    const float disc_r = 66.0f;

    {
      Gdiplus::GraphicsPath aura;
      aura.AddEllipse(cx - disc_r - 12.0f, cy - disc_r - 12.0f,
                      (disc_r + 12.0f) * 2.0f, (disc_r + 12.0f) * 2.0f);
      Gdiplus::PathGradientBrush pgb(&aura);
      pgb.SetCenterPoint(Gdiplus::PointF(cx, cy));
      pgb.SetCenterColor(Gdiplus::Color(110, glow.GetR(), glow.GetG(), glow.GetB()));
      Gdiplus::Color surr(0, glow.GetR(), glow.GetG(), glow.GetB());
      int count = 1;
      pgb.SetSurroundColors(&surr, &count);
      g.FillPath(&pgb, &aura);

      Gdiplus::Pen outer_ring(
          Gdiplus::Color(240, primary.GetR(), primary.GetG(), primary.GetB()), 3.2f);
      g.DrawEllipse(&outer_ring, cx - disc_r - 2.0f, cy - disc_r - 2.0f,
                    (disc_r + 2.0f) * 2.0f, (disc_r + 2.0f) * 2.0f);
      Gdiplus::Pen accent_arc(
          Gdiplus::Color(220, secondary.GetR(), secondary.GetG(), secondary.GetB()), 2.2f);
      g.DrawArc(&accent_arc, cx - disc_r - 5.0f, cy - disc_r - 5.0f,
                (disc_r + 5.0f) * 2.0f, (disc_r + 5.0f) * 2.0f,
                static_cast<Gdiplus::REAL>(rotation_deg_), 155.0f);
    }

    DrawRotatedDiscBitmap(g, hub_disc_bmp_.get(), cx, cy, disc_r - 1.5f,
                          rotation_deg_, primary, secondary);

    if (!is_playing_) {
      Gdiplus::SolidBrush badge(Gdiplus::Color(165, 16, 16, 22));
      g.FillEllipse(&badge, cx - 16.0f, cy - 16.0f, 32.0f, 32.0f);
      Gdiplus::SolidBrush tri_brush(Gdiplus::Color(240, 255, 255, 255));
      Gdiplus::PointF tri[3] = {
          Gdiplus::PointF(cx - 4.0f, cy - 7.0f),
          Gdiplus::PointF(cx - 4.0f, cy + 7.0f),
          Gdiplus::PointF(cx + 8.0f, cy),
      };
      g.FillPolygon(&tri_brush, tri, 3);
    }

    // 3. Top-right 4 glass action buttons
    DrawHubButtons(g, primary);

    // 4. "NOW PLAYING" micro-label + Current Track Row
    Gdiplus::FontFamily ff(L"Segoe UI");
    Gdiplus::Font label_font(&ff, 9.5f, Gdiplus::FontStyleBold, Gdiplus::UnitPixel);
    Gdiplus::Font title_font(&ff, 13.5f, Gdiplus::FontStyleBold, Gdiplus::UnitPixel);
    Gdiplus::Font artist_font(&ff, 11.5f, Gdiplus::FontStyleRegular, Gdiplus::UnitPixel);
    Gdiplus::Font next_title_font(&ff, 12.0f, Gdiplus::FontStyleBold, Gdiplus::UnitPixel);
    Gdiplus::Font next_artist_font(&ff, 10.5f, Gdiplus::FontStyleRegular, Gdiplus::UnitPixel);

    Gdiplus::StringFormat line_fmt;
    line_fmt.SetAlignment(Gdiplus::StringAlignmentNear);
    line_fmt.SetLineAlignment(Gdiplus::StringAlignmentNear);
    line_fmt.SetTrimming(Gdiplus::StringTrimmingEllipsisCharacter);
    line_fmt.SetFormatFlags(Gdiplus::StringFormatFlagsNoWrap);

    Gdiplus::SolidBrush tag_brush(primary);
    g.DrawString(is_playing_ ? L"NOW PLAYING" : L"PAUSED", -1, &label_font,
                 Gdiplus::RectF(176.0f, 48.0f, 200.0f, 14.0f), &line_fmt, &tag_brush);

    if (hub_cur_thumb_) {
      g.DrawImage(hub_cur_thumb_.get(), Gdiplus::RectF(176.0f, 65.0f, 34.0f, 34.0f));
    } else {
      Gdiplus::GraphicsPath tp;
      AddRoundRect(&tp, 176.0f, 65.0f, 34.0f, 34.0f, 7.0f);
      Gdiplus::SolidBrush tb(Gdiplus::Color(180, 40, 40, 52));
      g.FillPath(&tb, &tp);
    }
    Gdiplus::SolidBrush white_brush(Gdiplus::Color(250, 252, 255, 255));
    Gdiplus::SolidBrush muted_brush(Gdiplus::Color(210, 214, 218, 228));
    g.DrawString(track_title_.c_str(), -1, &title_font,
                 Gdiplus::RectF(218.0f, 64.0f, 198.0f, 18.0f), &line_fmt, &white_brush);
    g.DrawString(track_artist_.c_str(), -1, &artist_font,
                 Gdiplus::RectF(218.0f, 82.0f, 198.0f, 16.0f), &line_fmt, &muted_brush);

    if (!next_title_.empty()) {
      if (hub_next_thumb_) {
        g.DrawImage(hub_next_thumb_.get(), Gdiplus::RectF(176.0f, 114.0f, 30.0f, 30.0f));
      } else {
        Gdiplus::GraphicsPath tp;
        AddRoundRect(&tp, 176.0f, 114.0f, 30.0f, 30.0f, 6.0f);
        Gdiplus::SolidBrush tb(Gdiplus::Color(150, 34, 34, 44));
        g.FillPath(&tb, &tp);
      }
      Gdiplus::SolidBrush next_white(Gdiplus::Color(236, 240, 244, 250));
      Gdiplus::SolidBrush next_muted(Gdiplus::Color(188, 192, 198, 210));
      g.DrawString(next_title_.c_str(), -1, &next_title_font,
                   Gdiplus::RectF(214.0f, 113.0f, 202.0f, 16.0f), &line_fmt, &next_white);
      g.DrawString(next_artist_.c_str(), -1, &next_artist_font,
                   Gdiplus::RectF(214.0f, 129.0f, 202.0f, 14.0f), &line_fmt, &next_muted);
    }

    CommitLayeredWindow(hub_surf_);
  }

  LayeredSurface* SurfaceForKind(WindowKind kind) {
    switch (kind) {
      case WindowKind::kLyrics:
        return &lyrics_surf_;
      case WindowKind::kVinyl:
        return &vinyl_surf_;
      case WindowKind::kHub:
        return &hub_surf_;
      case WindowKind::kStage:
        return &stage_surf_;
    }
    return nullptr;
  }

  void SendActionToDart(const std::string& action) {
    if (!channel_) return;
    flutter::EncodableMap args;
    args[flutter::EncodableValue("action")] = flutter::EncodableValue(action);
    channel_->InvokeMethod("onWidgetAction",
                           std::make_unique<flutter::EncodableValue>(args));
  }

  void SendPositionsToDart() {
    if (!channel_) return;
    flutter::EncodableMap args;
    RECT r{};
    if (lyrics_surf_.hwnd && GetWindowRect(lyrics_surf_.hwnd, &r)) {
      lyrics_x_ = r.left;
      lyrics_y_ = r.top;
    }
    if (vinyl_surf_.hwnd && GetWindowRect(vinyl_surf_.hwnd, &r)) {
      vinyl_x_ = r.left;
      vinyl_y_ = r.top;
    }
    if (hub_surf_.hwnd && GetWindowRect(hub_surf_.hwnd, &r)) {
      hub_x_ = r.left;
      hub_y_ = r.top;
    }
    args[flutter::EncodableValue("lyricsX")] = flutter::EncodableValue(lyrics_x_);
    args[flutter::EncodableValue("lyricsY")] = flutter::EncodableValue(lyrics_y_);
    args[flutter::EncodableValue("vinylX")] = flutter::EncodableValue(vinyl_x_);
    args[flutter::EncodableValue("vinylY")] = flutter::EncodableValue(vinyl_y_);
    args[flutter::EncodableValue("hubX")] = flutter::EncodableValue(hub_x_);
    args[flutter::EncodableValue("hubY")] = flutter::EncodableValue(hub_y_);
    channel_->InvokeMethod("onPositionsChanged",
                           std::make_unique<flutter::EncodableValue>(args));
  }

  static bool PointInRectF(const Gdiplus::RectF& r, float x, float y) {
    return x >= r.X && x <= (r.X + r.Width) && y >= r.Y && y <= (r.Y + r.Height);
  }

  int HitTestHubButton(int x, int y) const {
    float fx = static_cast<float>(x) / hub_scale_;
    float fy = static_cast<float>(y) / hub_scale_;
    for (int i = 0; i < 4; ++i) {
      if (PointInRectF(HubButtonRect(i), fx, fy)) return i;
    }
    return -1;
  }

  static LRESULT CALLBACK StaticWndProc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp) {
    if (msg == WM_NCCREATE) {
      auto* cs = reinterpret_cast<CREATESTRUCTW*>(lp);
      SetWindowLongPtrW(hwnd, GWLP_USERDATA,
                        reinterpret_cast<LONG_PTR>(cs->lpCreateParams));
      return TRUE;
    }
    intptr_t raw_kind = GetWindowLongPtrW(hwnd, GWLP_USERDATA);
    return Instance().HandleSubWndProc(
        hwnd, static_cast<WindowKind>(raw_kind), msg, wp, lp);
  }

  LRESULT HandleSubWndProc(HWND hwnd, WindowKind kind, UINT msg, WPARAM wp,
                           LPARAM lp) {
    LayeredSurface* surf = SurfaceForKind(kind);
    if (!surf) return DefWindowProcW(hwnd, msg, wp, lp);

    switch (msg) {
      case WM_WINDOWPOSCHANGING: {
        if (kind == WindowKind::kStage) {
          auto* wp_pos = reinterpret_cast<WINDOWPOS*>(lp);
          if (wp_pos) {
            wp_pos->hwndInsertAfter = HWND_BOTTOM;
            wp_pos->flags |= SWP_NOACTIVATE;
          }
          return 0;
        }
        break;
      }

      case WM_PAINT: {
        if (kind == WindowKind::kStage && !stage_is_layered_ && stage_surf_.mem_dc) {
          PAINTSTRUCT ps{};
          HDC dc = BeginPaint(hwnd, &ps);
          BitBlt(dc, 0, 0, stage_surf_.width, stage_surf_.height,
                 stage_surf_.mem_dc, 0, 0, SRCCOPY);
          EndPaint(hwnd, &ps);
          return 0;
        }
        break;
      }

      case WM_ARGON_STAGE_TICK: {
        stage_tick_in_flight_.store(false);
        if (kind == WindowKind::kStage && stage_enabled_ && (stage_animating_ || is_playing_)) {
          RenderStage();
        }
        return 0;
      }

      case WM_ARGON_LYRICS_TICK: {
        lyrics_tick_in_flight_.store(false);
        if (kind == WindowKind::kLyrics && lyrics_animating_) {
          RenderLyrics();
        }
        return 0;
      }

      case WM_ARGON_ANIM_TICK: {
        tick_in_flight_.store(false);
        if (enabled_ && is_playing_) {
          ULONGLONG now = GetTickCount64();
          float dt = static_cast<float>(std::min<ULONGLONG>(100, now - last_tick_ms_)) / 1000.0f;
          last_tick_ms_ = now;
          rotation_deg_ = std::fmod(rotation_deg_ + 36.0 * dt, 360.0);
          float rise_k = 1.0f - std::exp(-22.0f * dt);
          float fall_k = 1.0f - std::exp(-9.5f * dt);
          for (int i = 0; i < kBarCount; ++i) {
            float target = target_bars_[i];
            float speed = (target > smooth_bars_[i]) ? rise_k : fall_k;
            smooth_bars_[i] += (target - smooth_bars_[i]) * speed;
          }
          if (show_vinyl_ && vinyl_surf_.hwnd) RenderVinyl();
          if (show_hub_ && hub_surf_.hwnd) RenderHub();
        }
        return 0;
      }

      case WM_TIMER: {
        if (wp == kLyricsAnimTimerId && kind == WindowKind::kLyrics) {
          RenderLyrics();
          return 0;
        }
        if (wp == kAnimTimerId) {
          ULONGLONG now = GetTickCount64();
          float dt = static_cast<float>(std::min<ULONGLONG>(100, now - last_tick_ms_)) / 1000.0f;
          last_tick_ms_ = now;
          if (is_playing_) {
            rotation_deg_ = std::fmod(rotation_deg_ + 36.0 * dt, 360.0);
          }
          for (int i = 0; i < kBarCount; ++i) {
            float target = is_playing_ ? target_bars_[i] : 0.0f;
            float speed = (target > smooth_bars_[i]) ? 0.58f : 0.25f;
            smooth_bars_[i] += (target - smooth_bars_[i]) * speed;
          }
          if (show_vinyl_ && vinyl_surf_.hwnd) RenderVinyl();
          if (show_hub_ && hub_surf_.hwnd) RenderHub();
          return 0;
        }
        break;
      }

      case WM_LBUTTONDOWN: {
        int lx = GET_X_LPARAM(lp);
        int ly = GET_Y_LPARAM(lp);

        if (kind == WindowKind::kHub) {
          int btn = HitTestHubButton(lx, ly);
          if (btn >= 0) {
            switch (btn) {
              case 0:
                SendActionToDart("cycleStyle");
                break;
              case 1:
                SendActionToDart("toggleVisuals");
                break;
              case 2:
                SendActionToDart("toggleLock");
                break;
              case 3:
                SendActionToDart("close");
                break;
            }
            return 0;
          }
          if (PointInRectF(HubDiscRect(), static_cast<float>(lx) / hub_scale_,
                           static_cast<float>(ly) / hub_scale_)) {
            SendActionToDart("playPause");
            return 0;
          }
        }

        if (!locked_) {
          surf->dragging = true;
          GetCursorPos(&surf->drag_start_cursor);
          RECT wr{};
          GetWindowRect(hwnd, &wr);
          surf->drag_start_win.x = wr.left;
          surf->drag_start_win.y = wr.top;
          SetCapture(hwnd);
        } else if (kind == WindowKind::kHub) {
          float fx = static_cast<float>(lx) / hub_scale_;
          float fy = static_cast<float>(ly) / hub_scale_;
          if (PointInRectF(HubNextRowRect(), fx, fy) && !next_title_.empty()) {
            SendActionToDart("next");
          } else if (PointInRectF(HubCurrentRowRect(), fx, fy)) {
            SendActionToDart("focusApp");
          }
        }
        return 0;
      }

      case WM_MOUSEMOVE: {
        if (surf->dragging) {
          POINT cur{};
          GetCursorPos(&cur);
          int nx = surf->drag_start_win.x + (cur.x - surf->drag_start_cursor.x);
          int ny = surf->drag_start_win.y + (cur.y - surf->drag_start_cursor.y);
          SetWindowPos(hwnd, nullptr, nx, ny, 0, 0,
                       SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE);
          return 0;
        }
        if (kind == WindowKind::kHub) {
          if (!surf->tracking_mouse) {
            TRACKMOUSEEVENT tme{sizeof(TRACKMOUSEEVENT), TME_LEAVE, hwnd, 0};
            TrackMouseEvent(&tme);
            surf->tracking_mouse = true;
          }
          int btn = HitTestHubButton(GET_X_LPARAM(lp), GET_Y_LPARAM(lp));
          if (btn != hovered_hub_button_) {
            hovered_hub_button_ = btn;
            RenderHub();
          }
        }
        return 0;
      }

      case WM_MOUSELEAVE: {
        surf->tracking_mouse = false;
        if (kind == WindowKind::kHub && hovered_hub_button_ != -1) {
          hovered_hub_button_ = -1;
          RenderHub();
        }
        return 0;
      }

      case WM_LBUTTONUP: {
        if (surf->dragging) {
          surf->dragging = false;
          ReleaseCapture();
          POINT cur{};
          GetCursorPos(&cur);
          int moved = std::abs(cur.x - surf->drag_start_cursor.x) +
                      std::abs(cur.y - surf->drag_start_cursor.y);
          if (moved <= 4 && kind == WindowKind::kHub) {
            float fx = static_cast<float>(GET_X_LPARAM(lp)) / hub_scale_;
            float fy = static_cast<float>(GET_Y_LPARAM(lp)) / hub_scale_;
            if (PointInRectF(HubNextRowRect(), fx, fy) && !next_title_.empty()) {
              SendActionToDart("next");
            } else if (PointInRectF(HubCurrentRowRect(), fx, fy)) {
              SendActionToDart("focusApp");
            }
          } else if (moved > 4) {
            SendPositionsToDart();
          }
        }
        return 0;
      }

      case WM_LBUTTONDBLCLK: {
        if (kind == WindowKind::kVinyl) {
          SendActionToDart("playPause");
        } else if (kind == WindowKind::kHub) {
          SendActionToDart("focusApp");
        }
        return 0;
      }

      case WM_DISPLAYCHANGE: {
        SyncVisibility();
        return 0;
      }
    }
    return DefWindowProcW(hwnd, msg, wp, lp);
  }

  static bool ReadBoolArg(const flutter::EncodableMap& map, const char* key,
                          bool fallback) {
    auto it = map.find(flutter::EncodableValue(key));
    if (it != map.end()) {
      if (const auto* b = std::get_if<bool>(&it->second)) return *b;
    }
    return fallback;
  }

  static int ReadIntArg(const flutter::EncodableMap& map, const char* key,
                        int fallback) {
    auto it = map.find(flutter::EncodableValue(key));
    if (it != map.end()) {
      if (const auto* v = std::get_if<int32_t>(&it->second)) return *v;
      if (const auto* v64 = std::get_if<int64_t>(&it->second)) {
        return static_cast<int>(*v64);
      }
    }
    return fallback;
  }

  static float ReadFloatArg(const flutter::EncodableMap& map, const char* key,
                            float fallback) {
    auto it = map.find(flutter::EncodableValue(key));
    if (it != map.end()) {
      if (const auto* d = std::get_if<double>(&it->second)) {
        return static_cast<float>(*d);
      }
      if (const auto* v = std::get_if<int32_t>(&it->second)) {
        return static_cast<float>(*v);
      }
    }
    return fallback;
  }

  static std::string ReadStringArg(const flutter::EncodableMap& map,
                                   const char* key, const std::string& fallback) {
    auto it = map.find(flutter::EncodableValue(key));
    if (it != map.end()) {
      if (const auto* s = std::get_if<std::string>(&it->second)) return *s;
    }
    return fallback;
  }

  void HandleMethodCall(
      const flutter::MethodCall<flutter::EncodableValue>& call,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
    const std::string& method = call.method_name();
    const auto* args = std::get_if<flutter::EncodableMap>(call.arguments());

    if (method == "configure") {
      if (args) {
        enabled_ = ReadBoolArg(*args, "enabled", enabled_);
        show_lyrics_ = ReadBoolArg(*args, "showLyrics", show_lyrics_);
        show_vinyl_ = ReadBoolArg(*args, "showVinyl", show_vinyl_);
        show_hub_ = ReadBoolArg(*args, "showHub", show_hub_);
        always_on_top_ = ReadBoolArg(*args, "alwaysOnTop", always_on_top_);
        locked_ = ReadBoolArg(*args, "locked", locked_);
        target_fps_ = std::clamp(ReadIntArg(*args, "fps", target_fps_), 10, 60);
        motion_blur_ = ReadBoolArg(*args, "motionBlur", motion_blur_);
        lyrics_font_ = Utf8ToWide(ReadStringArg(*args, "lyricsFont", "Segoe UI"));
        stage_enabled_ = ReadBoolArg(*args, "stageEnabled", stage_enabled_);
        stage_style_ = ReadStringArg(*args, "stageStyle", stage_style_);
        stage_backdrop_ = ReadStringArg(*args, "stageBackdrop", stage_backdrop_);
        stage_glow_border_ = ReadBoolArg(*args, "stageGlowBorder", stage_glow_border_);
        stage_scale_ = std::clamp(ReadFloatArg(*args, "stageScale", stage_scale_), 0.7f, 2.2f);
        vinyl_scale_ = std::clamp(ReadFloatArg(*args, "vinylScale", vinyl_scale_), 0.7f, 1.8f);
        lyrics_scale_ = std::clamp(ReadFloatArg(*args, "lyricsScale", lyrics_scale_), 0.7f, 1.8f);
        hub_scale_ = std::clamp(ReadFloatArg(*args, "hubScale", hub_scale_), 0.7f, 1.6f);
        style_mode_ = ReadStringArg(*args, "style", style_mode_);

        auto it_col = args->find(flutter::EncodableValue("accentArgb"));
        if (it_col != args->end()) {
          if (const auto* v64 = std::get_if<int64_t>(&it_col->second)) {
            theme_accent_argb_ = static_cast<uint32_t>(*v64);
          } else if (const auto* v32 = std::get_if<int32_t>(&it_col->second)) {
            theme_accent_argb_ = static_cast<uint32_t>(*v32);
          }
        }

        lyrics_x_ = ReadIntArg(*args, "lyricsX", lyrics_x_);
        lyrics_y_ = ReadIntArg(*args, "lyricsY", lyrics_y_);
        vinyl_x_ = ReadIntArg(*args, "vinylX", vinyl_x_);
        vinyl_y_ = ReadIntArg(*args, "vinylY", vinyl_y_);
        hub_x_ = ReadIntArg(*args, "hubX", hub_x_);
        hub_y_ = ReadIntArg(*args, "hubY", hub_y_);
      }
      SyncVisibility();
      result->Success();
      return;
    }

    if (method == "resetPositions") {
      lyrics_x_ = lyrics_y_ = -1;
      vinyl_x_ = vinyl_y_ = -1;
      hub_x_ = hub_y_ = -1;
      DestroyWidgetWindows();
      SyncVisibility();
      result->Success();
      return;
    }

    if (method == "updateTrack") {
      if (args) {
        is_playing_ = ReadBoolArg(*args, "isPlaying", is_playing_);
        track_id_ = ReadStringArg(*args, "trackId", track_id_);
        track_title_ = Utf8ToWide(ReadStringArg(*args, "title", "ArgonMusic"));
        track_artist_ = Utf8ToWide(ReadStringArg(*args, "artist", ""));
        next_title_ = Utf8ToWide(ReadStringArg(*args, "nextTitle", ""));
        next_artist_ = Utf8ToWide(ReadStringArg(*args, "nextArtist", ""));

        const std::string cov_key = ReadStringArg(*args, "coverKey", "");
        auto it_bytes = args->find(flutter::EncodableValue("coverBytes"));
        if (cov_key != current_cover_key_ || (!vinyl_disc_bmp_ && it_bytes != args->end())) {
          current_cover_key_ = cov_key;
          vinyl_disc_bmp_.reset();
          hub_disc_bmp_.reset();
          hub_cur_thumb_.reset();
          if (it_bytes != args->end()) {
            if (const auto* bytes =
                    std::get_if<std::vector<uint8_t>>(&it_bytes->second)) {
              if (auto raw = DecodeBitmapFromBytes(*bytes)) {
                vinyl_disc_bmp_ = MakeCircularBitmap(raw.get(), 220, true);
                hub_disc_bmp_ = MakeCircularBitmap(raw.get(), 170, false);
                hub_cur_thumb_ = MakeRoundedThumbBitmap(raw.get(), 72, 12.0f);
                int sw = GetSystemMetrics(SM_CXSCREEN);
                int sh = GetSystemMetrics(SM_CYSCREEN);
                stage_cover_bmp_ = MakeStageCoverBitmap(raw.get(), sw > 0 ? sw : 1280,
                                                        sh > 0 ? sh : 720);
              }
            }
          }
        }

        const std::string next_key = ReadStringArg(*args, "nextCoverKey", "");
        auto it_nbytes = args->find(flutter::EncodableValue("nextCoverBytes"));
        if (next_key != next_cover_key_ || (!hub_next_thumb_ && it_nbytes != args->end())) {
          next_cover_key_ = next_key;
          hub_next_thumb_.reset();
          if (it_nbytes != args->end()) {
            if (const auto* bytes =
                    std::get_if<std::vector<uint8_t>>(&it_nbytes->second)) {
              if (auto raw = DecodeBitmapFromBytes(*bytes)) {
                hub_next_thumb_ = MakeRoundedThumbBitmap(raw.get(), 64, 10.0f);
              }
            }
          }
        }
      }

      if (enabled_) {
        if (!is_playing_) {
          std::fill(std::begin(target_bars_), std::end(target_bars_), 0.0f);
          std::fill(std::begin(smooth_bars_), std::end(smooth_bars_), 0.0f);
          beat_energy_ = 0.0f;
        }
        if (show_vinyl_ && vinyl_surf_.hwnd) RenderVinyl();
        if (show_hub_ && hub_surf_.hwnd) RenderHub();
        UpdateAnimTimerState();
      }
      if (stage_enabled_ && stage_surf_.hwnd) {
        RenderStage();
      }
      result->Success();
      return;
    }

    if (method == "updateStageFrame") {
      if (args && stage_enabled_) {
        stage_phrase_index_ = ReadIntArg(*args, "phraseIndex", stage_phrase_index_);
        int new_active = ReadIntArg(*args, "activeIndex", -1);
        int new_prev = ReadIntArg(*args, "prevIndex", -1);
        stage_nodes_.clear();
        stage_edges_.clear();

        auto read_str_list = [&](const char* key) {
          std::vector<std::wstring> out;
          auto it = args->find(flutter::EncodableValue(key));
          if (it != args->end()) {
            if (const auto* lst = std::get_if<flutter::EncodableList>(&it->second)) {
              for (const auto& el : *lst) {
                if (const auto* s = std::get_if<std::string>(&el)) {
                  out.push_back(Utf8ToWide(*s));
                }
              }
            }
          }
          return out;
        };
        auto read_dbl_list = [&](const char* key) {
          std::vector<float> out;
          auto it = args->find(flutter::EncodableValue(key));
          if (it != args->end()) {
            if (const auto* lst = std::get_if<flutter::EncodableList>(&it->second)) {
              for (const auto& el : *lst) {
                if (const auto* d = std::get_if<double>(&el)) {
                  out.push_back(static_cast<float>(*d));
                } else if (const auto* iv = std::get_if<int32_t>(&el)) {
                  out.push_back(static_cast<float>(*iv));
                }
              }
            }
          }
          return out;
        };
        auto read_int_list = [&](const char* key) {
          std::vector<int> out;
          auto it = args->find(flutter::EncodableValue(key));
          if (it != args->end()) {
            if (const auto* lst = std::get_if<flutter::EncodableList>(&it->second)) {
              for (const auto& el : *lst) {
                if (const auto* iv = std::get_if<int32_t>(&el)) {
                  out.push_back(*iv);
                } else if (const auto* i64 = std::get_if<int64_t>(&el)) {
                  out.push_back(static_cast<int>(*i64));
                }
              }
            }
          }
          return out;
        };

        auto words = read_str_list("words");
        auto symbols = read_str_list("symbols");
        auto xs = read_dbl_list("xs");
        auto ys = read_dbl_list("ys");
        auto emph = read_int_list("emph");
        auto lines = read_int_list("lines");
        for (size_t i = 0; i < words.size(); ++i) {
          argon_stage::StageWordNode n;
          n.text = words[i];
          if (i < symbols.size()) n.symbol = symbols[i];
          if (i < xs.size()) n.x_norm = xs[i];
          if (i < ys.size()) n.y_norm = ys[i];
          if (i < emph.size()) n.emphasized = (emph[i] != 0);
          if (i < lines.size()) n.line_index = lines[i];
          stage_nodes_.push_back(std::move(n));
        }

        auto ef = read_int_list("edgesFrom");
        auto et = read_int_list("edgesTo");
        auto es = read_int_list("edgesSec");
        size_t ec = std::min(ef.size(), et.size());
        for (size_t i = 0; i < ec; ++i) {
          argon_stage::StageEdge e;
          e.from_index = ef[i];
          e.to_index = et[i];
          e.secondary = (i < es.size() && es[i] != 0);
          stage_edges_.push_back(e);
        }

        bool changed_word = (new_active != stage_active_idx_);
        stage_active_idx_ = new_active;
        stage_prev_idx_ = new_prev;
        if (stage_surf_.hwnd) {
          if (changed_word && new_active >= 0) {
            StartStageAnim();
          }
          RenderStage();
        }
      }
      result->Success();
      return;
    }

    if (method == "updateLyrics") {
      if (args) {
        std::wstring next_prev = Utf8ToWide(ReadStringArg(*args, "prevLine", ""));
        std::wstring next_cur = Utf8ToWide(ReadStringArg(*args, "line", ""));
        std::wstring next_up = Utf8ToWide(ReadStringArg(*args, "nextLine", ""));
        int next_idx = ReadIntArg(*args, "lineIndex", -1);
        if (next_cur != lyric_line_ || next_prev != prev_lyric_line_ ||
            next_up != next_lyric_line_ || next_idx != lyric_line_index_) {
          bool should_animate = !lyric_line_.empty() && !next_cur.empty() &&
                                (next_cur != lyric_line_);
          prev_lyric_line_ = next_prev;
          lyric_line_ = next_cur;
          next_lyric_line_ = next_up;
          lyric_line_index_ = next_idx;
          if (enabled_ && show_lyrics_ && lyrics_surf_.hwnd) {
            if (should_animate) {
              StartLyricsAnim();
            } else {
              StopLyricsAnimTimer();
            }
            RenderLyrics();
          }
        }
      }
      result->Success();
      return;
    }

    if (method == "updateSpectrum") {
      if (enabled_ && args) {
        auto it_bars = args->find(flutter::EncodableValue("bars"));
        if (it_bars != args->end()) {
          if (const auto* bytes =
                  std::get_if<std::vector<uint8_t>>(&it_bars->second)) {
            size_t n = std::min<size_t>(kBarCount, bytes->size());
            for (size_t i = 0; i < n; ++i) {
              float normalized = static_cast<float>((*bytes)[i]) / 255.0f;
              target_bars_[i] = std::pow(normalized, 0.72f);
            }
          }
        }
        auto it_beat = args->find(flutter::EncodableValue("beat"));
        if (it_beat != args->end()) {
          if (const auto* bv = std::get_if<double>(&it_beat->second)) {
            beat_energy_ = static_cast<float>(std::clamp(*bv, 0.0, 1.0));
          }
        }
      }
      result->Success();
      return;
    }

    if (method == "focusMainApp") {
      if (main_hwnd_ && IsWindow(main_hwnd_)) {
        if (IsIconic(main_hwnd_)) ShowWindow(main_hwnd_, SW_RESTORE);
        SetForegroundWindow(main_hwnd_);
      }
      result->Success();
      return;
    }

    result->NotImplemented();
  }
};

#endif  // RUNNER_WINDOWS_DESKTOP_WIDGET_H_
