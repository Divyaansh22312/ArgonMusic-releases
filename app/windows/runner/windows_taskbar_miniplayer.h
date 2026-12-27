#ifndef RUNNER_WINDOWS_TASKBAR_MINIPLAYER_H_
#define RUNNER_WINDOWS_TASKBAR_MINIPLAYER_H_

#include <windows.h>
#include <windowsx.h>
#include <gdiplus.h>
#include <shlwapi.h>

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <memory>
#include <string>
#include <vector>

// Native Win32 Taskbar Miniplayer Bar for ArgonMusic (Windows 10/11).
// Docks cleanly onto the Windows Taskbar with song title, Previous / Play-Pause / Next
// buttons, interactive seekable duration bar, and free drag-anywhere repositioning
// along the taskbar (plus Left / Center / Right / Custom position presets).
// Destroys immediately when ArgonMusic exits (zero background/lingering processes).
class WindowsTaskbarMiniPlayer {
 public:
  static WindowsTaskbarMiniPlayer& Instance() {
    static WindowsTaskbarMiniPlayer instance;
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

    RegisterWindowClass();

    channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
        messenger, "com.argonmusic.app/windows_taskbar_miniplayer",
        &flutter::StandardMethodCodec::GetInstance());

    channel_->SetMethodCallHandler(
        [this](const flutter::MethodCall<flutter::EncodableValue>& call,
               std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
          HandleMethodCall(call, std::move(result));
        });
  }

  void Destroy() {
    enabled_ = false;
    DestroyMiniWindow();
    ReleaseDib();
    cover_bmp_.reset();
    channel_.reset();
    main_hwnd_ = nullptr;
    if (gdiplus_started_) {
      Gdiplus::GdiplusShutdown(gdiplus_token_);
      gdiplus_started_ = false;
      gdiplus_token_ = 0;
    }
  }

  ~WindowsTaskbarMiniPlayer() { Destroy(); }

 private:
  WindowsTaskbarMiniPlayer() = default;
  WindowsTaskbarMiniPlayer(const WindowsTaskbarMiniPlayer&) = delete;
  WindowsTaskbarMiniPlayer& operator=(const WindowsTaskbarMiniPlayer&) = delete;

  static constexpr wchar_t kClassName[] = L"ArgonTaskbarMiniPlayerWnd";
  static constexpr UINT_PTR kZOrderTimerId = 0x6101;
  static constexpr int kBarWidth = 336;
  static constexpr int kDefaultBarHeight = 40;

  HWND main_hwnd_ = nullptr;
  HWND hwnd_ = nullptr;
  ULONG_PTR gdiplus_token_ = 0;
  bool gdiplus_started_ = false;
  bool class_registered_ = false;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;

  HDC mem_dc_ = nullptr;
  HBITMAP dib_ = nullptr;
  HBITMAP old_bmp_ = nullptr;
  void* bits_ = nullptr;
  int width_ = kBarWidth;
  int height_ = kDefaultBarHeight;

  bool enabled_ = false;
  std::string position_mode_ = "left";  // left, center, right, custom
  double custom_x_norm_ = -1.0;          // 0.0..1.0 along taskbar width
  bool is_playing_ = false;
  std::wstring title_ = L"ArgonMusic";
  std::wstring artist_ = L"Ready to play";
  int64_t position_ms_ = 0;
  int64_t duration_ms_ = 0;
  uint32_t accent_argb_ = 0xFFE6C16E;
  std::string cover_key_;
  std::unique_ptr<Gdiplus::Bitmap> cover_bmp_;

  int hovered_btn_ = -1;  // 0=prev, 1=playpause, 2=next
  bool dragging_ = false;
  bool did_drag_move_ = false;
  bool tracking_mouse_ = false;
  POINT drag_start_cursor_{};
  int drag_start_win_x_ = 0;

  static std::wstring Utf8ToWide(const std::string& utf8) {
    if (utf8.empty()) return L"";
    int len = MultiByteToWideChar(CP_UTF8, 0, utf8.c_str(), -1, nullptr, 0);
    if (len <= 0) return L"";
    std::wstring out(static_cast<size_t>(len - 1), L'\0');
    MultiByteToWideChar(CP_UTF8, 0, utf8.c_str(), -1, out.data(), len);
    return out;
  }

  void RegisterWindowClass() {
    if (class_registered_) return;
    WNDCLASSEXW wc{};
    wc.cbSize = sizeof(WNDCLASSEXW);
    wc.lpfnWndProc = StaticWndProc;
    wc.hInstance = GetModuleHandleW(nullptr);
    wc.hCursor = LoadCursorW(nullptr, IDC_ARROW);
    wc.lpszClassName = kClassName;
    if (RegisterClassExW(&wc) || GetLastError() == ERROR_CLASS_ALREADY_EXISTS) {
      class_registered_ = true;
    }
  }

  void ReleaseDib() {
    if (mem_dc_ && old_bmp_) {
      SelectObject(mem_dc_, old_bmp_);
      old_bmp_ = nullptr;
    }
    if (dib_) {
      DeleteObject(dib_);
      dib_ = nullptr;
    }
    if (mem_dc_) {
      DeleteDC(mem_dc_);
      mem_dc_ = nullptr;
    }
    bits_ = nullptr;
  }

  bool EnsureDib(int w, int h) {
    if (w <= 0 || h <= 0) return false;
    if (mem_dc_ && dib_ && width_ == w && height_ == h) {
      std::memset(bits_, 0, static_cast<size_t>(w) * h * 4);
      return true;
    }
    ReleaseDib();
    HDC screen = GetDC(nullptr);
    mem_dc_ = CreateCompatibleDC(screen);
    BITMAPINFO bmi{};
    bmi.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
    bmi.bmiHeader.biWidth = w;
    bmi.bmiHeader.biHeight = -h;
    bmi.bmiHeader.biPlanes = 1;
    bmi.bmiHeader.biBitCount = 32;
    bmi.bmiHeader.biCompression = BI_RGB;
    dib_ = CreateDIBSection(screen, &bmi, DIB_RGB_COLORS, &bits_, nullptr, 0);
    ReleaseDC(nullptr, screen);
    if (!mem_dc_ || !dib_ || !bits_) {
      ReleaseDib();
      return false;
    }
    old_bmp_ = static_cast<HBITMAP>(SelectObject(mem_dc_, dib_));
    width_ = w;
    height_ = h;
    std::memset(bits_, 0, static_cast<size_t>(w) * h * 4);
    return true;
  }

  RECT GetTaskbarRect() const {
    HWND tray = FindWindowW(L"Shell_TrayWnd", nullptr);
    RECT rc{};
    if (tray && GetWindowRect(tray, &rc) && (rc.right - rc.left) > 100 && (rc.bottom - rc.top) > 16) {
      return rc;
    }
    // Fallback to bottom edge of primary monitor
    int sw = GetSystemMetrics(SM_CXSCREEN);
    int sh = GetSystemMetrics(SM_CYSCREEN);
    rc.left = 0;
    rc.right = sw;
    rc.top = sh - 48;
    rc.bottom = sh;
    return rc;
  }

  void ComputeWindowPlacement(int& out_x, int& out_y, int& out_w, int& out_h) const {
    RECT tray = GetTaskbarRect();
    int tray_w = tray.right - tray.left;
    int tray_h = tray.bottom - tray.top;
    out_w = std::min(kBarWidth, std::max(220, tray_w / 3));
    out_h = std::clamp(tray_h - 6, 32, 46);
    out_y = tray.top + (tray_h - out_h) / 2;

    int min_x = static_cast<int>(tray.left) + 8;
    int max_x = std::max(min_x, static_cast<int>(tray.right) - out_w - 8);
    int span = std::max(1, max_x - min_x);

    if (position_mode_ == "custom" && custom_x_norm_ >= 0.0 && custom_x_norm_ <= 1.0) {
      out_x = min_x + static_cast<int>(std::round(custom_x_norm_ * span));
    } else if (position_mode_ == "left") {
      // Sits cleanly on the left side of Windows 11 taskbar
      out_x = std::clamp(static_cast<int>(tray.left) + 12, min_x, max_x);
    } else if (position_mode_ == "center") {
      out_x = min_x + span / 2;
    } else {
      // "right": sits cleanly to the left of the system tray clock/icons
      out_x = std::clamp(static_cast<int>(tray.right) - out_w - 230, min_x, max_x);
    }
    out_x = std::clamp(out_x, min_x, max_x);
  }

  void EnsureMiniWindow() {
    if (hwnd_ && IsWindow(hwnd_)) return;
    int x = 0, y = 0, w = kBarWidth, h = kDefaultBarHeight;
    ComputeWindowPlacement(x, y, w, h);
    hwnd_ = CreateWindowExW(
        WS_EX_LAYERED | WS_EX_TOOLWINDOW | WS_EX_TOPMOST | WS_EX_NOACTIVATE,
        kClassName,
        L"ArgonMusic Taskbar Miniplayer",
        WS_POPUP,
        x, y, w, h,
        nullptr,
        nullptr,
        GetModuleHandleW(nullptr),
        this);
    if (hwnd_) {
      SetTimer(hwnd_, kZOrderTimerId, 1500, nullptr);
      ShowWindow(hwnd_, SW_SHOWNOACTIVATE);
      Render();
    }
  }

  void DestroyMiniWindow() {
    if (hwnd_) {
      KillTimer(hwnd_, kZOrderTimerId);
      DestroyWindow(hwnd_);
      hwnd_ = nullptr;
    }
  }

  void RepositionWindow() {
    if (!hwnd_ || !IsWindow(hwnd_)) return;
    int x = 0, y = 0, w = kBarWidth, h = kDefaultBarHeight;
    ComputeWindowPlacement(x, y, w, h);
    SetWindowPos(hwnd_, HWND_TOPMOST, x, y, w, h, SWP_NOACTIVATE | SWP_SHOWWINDOW);
    Render();
  }

  // Button geometry inside [width_ x height_] matching Windows taskbar media pill:
  // [Album Art (28x28)] [Prev] [Play/Pause] [Next] [Title • Artist]
  void GetButtonRects(RECT& prev_rc, RECT& play_rc, RECT& next_rc, RECT& prog_rc) const {
    const int btn_sz = 24;
    const int gap = 2;
    const int art_right = 6 + (height_ - 10) + 6;
    const int cy = (height_ - 2) / 2;

    int prev_l = art_right;
    int play_l = prev_l + btn_sz + gap;
    int next_l = play_l + btn_sz + gap;

    prev_rc = {prev_l, cy - btn_sz / 2, prev_l + btn_sz, cy + btn_sz / 2};
    play_rc = {play_l, cy - btn_sz / 2, play_l + btn_sz, cy + btn_sz / 2};
    next_rc = {next_l, cy - btn_sz / 2, next_l + btn_sz, cy + btn_sz / 2};
    prog_rc = {10, height_ - 6, width_ - 10, height_};
  }

  void UpdateCoverFromBytes(const std::vector<uint8_t>& bytes) {
    cover_bmp_.reset();
    if (bytes.empty() || !gdiplus_started_) return;
    HGLOBAL hMem = GlobalAlloc(GMEM_MOVEABLE, bytes.size());
    if (!hMem) return;
    void* ptr = GlobalLock(hMem);
    if (ptr) {
      std::memcpy(ptr, bytes.data(), bytes.size());
      GlobalUnlock(hMem);
    }
    IStream* stream = nullptr;
    if (SUCCEEDED(CreateStreamOnHGlobal(hMem, TRUE, &stream)) && stream) {
      auto decoded = std::unique_ptr<Gdiplus::Bitmap>(Gdiplus::Bitmap::FromStream(stream));
      stream->Release();
      if (decoded && decoded->GetLastStatus() == Gdiplus::Ok && decoded->GetWidth() > 0) {
        cover_bmp_ = std::move(decoded);
      }
    } else {
      GlobalFree(hMem);
    }
  }

  int HitTestButton(int x, int y) const {
    RECT rPrev{}, rPlay{}, rNext{}, rProg{};
    GetButtonRects(rPrev, rPlay, rNext, rProg);
    POINT pt{x, y};
    if (PtInRect(&rPrev, pt)) return 0;
    if (PtInRect(&rPlay, pt)) return 1;
    if (PtInRect(&rNext, pt)) return 2;
    return -1;
  }

  void Render() {
    if (!hwnd_ || !IsWindow(hwnd_) || !gdiplus_started_) return;
    RECT wr{};
    GetWindowRect(hwnd_, &wr);
    int w = std::max(220, static_cast<int>(wr.right - wr.left));
    int h = std::max(32, static_cast<int>(wr.bottom - wr.top));
    if (!EnsureDib(w, h)) return;

    Gdiplus::Graphics g(mem_dc_);
    g.SetSmoothingMode(Gdiplus::SmoothingModeHighQuality);
    g.SetTextRenderingHint(Gdiplus::TextRenderingHintAntiAliasGridFit);

    const uint8_t ar = static_cast<uint8_t>((accent_argb_ >> 16) & 0xFF);
    const uint8_t ag = static_cast<uint8_t>((accent_argb_ >> 8) & 0xFF);
    const uint8_t ab = static_cast<uint8_t>(accent_argb_ & 0xFF);

    // 1. Sleek Windows 11 Taskbar Pill Background
    const float rad = 9.0f;
    Gdiplus::GraphicsPath bg_path;
    const float fw = static_cast<float>(w) - 1.0f;
    const float fh = static_cast<float>(h) - 1.0f;
    bg_path.AddArc(0.5f, 0.5f, rad * 2, rad * 2, 180, 90);
    bg_path.AddArc(fw - rad * 2, 0.5f, rad * 2, rad * 2, 270, 90);
    bg_path.AddArc(fw - rad * 2, fh - rad * 2, rad * 2, rad * 2, 0, 90);
    bg_path.AddArc(0.5f, fh - rad * 2, rad * 2, rad * 2, 90, 90);
    bg_path.CloseFigure();

    Gdiplus::LinearGradientBrush bg_brush(
        Gdiplus::PointF(0, 0),
        Gdiplus::PointF(fw, fh),
        Gdiplus::Color(242, 31, 35, 44),
        Gdiplus::Color(246, 24, 27, 35));
    g.FillPath(&bg_brush, &bg_path);

    Gdiplus::Pen border_pen(Gdiplus::Color(52, 255, 255, 255), 1.0f);
    g.DrawPath(&border_pen, &bg_path);

    // 2. Rounded Square Album Art on far left
    const float art_sz = std::max(22.0f, fh - 10.0f);
    const float art_x = 6.0f;
    const float art_y = (fh - art_sz) * 0.5f;
    {
      Gdiplus::GraphicsPath clip_p;
      const float arad = 5.0f;
      clip_p.AddArc(art_x, art_y, arad * 2, arad * 2, 180, 90);
      clip_p.AddArc(art_x + art_sz - arad * 2, art_y, arad * 2, arad * 2, 270, 90);
      clip_p.AddArc(art_x + art_sz - arad * 2, art_y + art_sz - arad * 2, arad * 2, arad * 2, 0, 90);
      clip_p.AddArc(art_x, art_y + art_sz - arad * 2, arad * 2, arad * 2, 90, 90);
      clip_p.CloseFigure();

      if (cover_bmp_) {
        Gdiplus::GraphicsState st = g.Save();
        g.SetClip(&clip_p);
        g.SetInterpolationMode(Gdiplus::InterpolationModeHighQualityBicubic);
        g.DrawImage(cover_bmp_.get(), Gdiplus::RectF(art_x, art_y, art_sz, art_sz));
        g.Restore(st);
      } else {
        Gdiplus::LinearGradientBrush artBrush(
            Gdiplus::PointF(art_x, art_y),
            Gdiplus::PointF(art_x + art_sz, art_y + art_sz),
            Gdiplus::Color(255, ar, ag, ab),
            Gdiplus::Color(255, 42, 48, 66));
        g.FillPath(&artBrush, &clip_p);
      }
    }

    // 3. Transport buttons: Prev (0), Play/Pause (1), Next (2) right next to album art
    RECT rPrev{}, rPlay{}, rNext{}, rProg{};
    GetButtonRects(rPrev, rPlay, rNext, rProg);

    auto draw_btn_hover = [&](const RECT& r, int idx) {
      if (hovered_btn_ == idx) {
        Gdiplus::SolidBrush b(Gdiplus::Color(48, 255, 255, 255));
        g.FillEllipse(&b,
                      static_cast<float>(r.left),
                      static_cast<float>(r.top),
                      static_cast<float>(r.right - r.left),
                      static_cast<float>(r.bottom - r.top));
      }
    };
    draw_btn_hover(rPrev, 0);
    draw_btn_hover(rPlay, 1);
    draw_btn_hover(rNext, 2);

    Gdiplus::SolidBrush icon_white(Gdiplus::Color(246, 248, 250, 255));

    // Prev glyph
    {
      float cx = (rPrev.left + rPrev.right) * 0.5f;
      float cy = (rPrev.top + rPrev.bottom) * 0.5f;
      g.FillRectangle(&icon_white, cx - 5.2f, cy - 4.8f, 1.9f, 9.6f);
      Gdiplus::PointF pts[3] = {
          {cx + 4.8f, cy - 4.8f},
          {cx - 2.4f, cy},
          {cx + 4.8f, cy + 4.8f},
      };
      g.FillPolygon(&icon_white, pts, 3);
    }

    // Play / Pause glyph (crisp white, matching sleek Windows taskbar player)
    {
      float cx = (rPlay.left + rPlay.right) * 0.5f;
      float cy = (rPlay.top + rPlay.bottom) * 0.5f;
      if (is_playing_) {
        g.FillRectangle(&icon_white, cx - 4.2f, cy - 5.4f, 2.8f, 10.8f);
        g.FillRectangle(&icon_white, cx + 1.4f, cy - 5.4f, 2.8f, 10.8f);
      } else {
        Gdiplus::PointF pts[3] = {
            {cx - 3.6f, cy - 5.8f},
            {cx + 5.6f, cy},
            {cx - 3.6f, cy + 5.8f},
        };
        g.FillPolygon(&icon_white, pts, 3);
      }
    }

    // Next glyph
    {
      float cx = (rNext.left + rNext.right) * 0.5f;
      float cy = (rNext.top + rNext.bottom) * 0.5f;
      Gdiplus::PointF pts[3] = {
          {cx - 4.8f, cy - 4.8f},
          {cx + 2.4f, cy},
          {cx - 4.8f, cy + 4.8f},
      };
      g.FillPolygon(&icon_white, pts, 3);
      g.FillRectangle(&icon_white, cx + 3.3f, cy - 4.8f, 1.9f, 9.6f);
    }

    // 4. Single-line crisp "Title • Artist" to the right of controls
    const float text_left = static_cast<float>(rNext.right) + 8.0f;
    const float text_w = std::max(50.0f, fw - text_left - 10.0f);
    std::wstring combined = title_;
    if (!artist_.empty()) {
      combined += L" \u2022 ";
      combined += artist_;
    }

    Gdiplus::FontFamily ff(L"Segoe UI");
    Gdiplus::Font label_font(&ff, 9.2f, Gdiplus::FontStyleBold, Gdiplus::UnitPoint);
    Gdiplus::SolidBrush label_brush(Gdiplus::Color(246, 245, 247, 252));

    Gdiplus::StringFormat sf;
    sf.SetTrimming(Gdiplus::StringTrimmingEllipsisCharacter);
    sf.SetFormatFlags(Gdiplus::StringFormatFlagsNoWrap);
    sf.SetLineAlignment(Gdiplus::StringAlignmentCenter);

    Gdiplus::RectF text_rect(text_left, 1.0f, text_w, fh - 4.0f);
    g.DrawString(combined.c_str(), -1, &label_font, text_rect, &sf, &label_brush);

    // 5. Subtle progress hairline along bottom edge
    const float bar_x = 10.0f;
    const float bar_y = fh - 2.8f;
    const float bar_w = std::max(20.0f, fw - 20.0f);
    const float bar_h = 1.8f;

    Gdiplus::SolidBrush track_bg(Gdiplus::Color(32, 255, 255, 255));
    g.FillRectangle(&track_bg, bar_x, bar_y, bar_w, bar_h);

    double frac = 0.0;
    if (duration_ms_ > 0) {
      frac = std::clamp(static_cast<double>(position_ms_) / static_cast<double>(duration_ms_), 0.0, 1.0);
    }
    if (frac > 0.002) {
      Gdiplus::SolidBrush track_fg(Gdiplus::Color(235, ar, ag, ab));
      g.FillRectangle(&track_fg, bar_x, bar_y, static_cast<float>(bar_w * frac), bar_h);
    }

    // Commit layered surface via UpdateLayeredWindow
    POINT pt_src{0, 0};
    SIZE sz{w, h};
    BLENDFUNCTION blend{};
    blend.BlendOp = AC_SRC_OVER;
    blend.SourceConstantAlpha = 255;
    blend.AlphaFormat = AC_SRC_ALPHA;
    HDC screen = GetDC(nullptr);
    UpdateLayeredWindow(hwnd_, screen, nullptr, &sz, mem_dc_, &pt_src, 0, &blend, ULW_ALPHA);
    ReleaseDC(nullptr, screen);
  }

  void HandleMethodCall(
      const flutter::MethodCall<flutter::EncodableValue>& call,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
    const auto* args = std::get_if<flutter::EncodableMap>(call.arguments());

    if (call.method_name() == "configure") {
      if (args) {
        auto get_bool = [&](const char* k, bool def) {
          auto it = args->find(flutter::EncodableValue(k));
          if (it != args->end()) {
            if (auto* v = std::get_if<bool>(&it->second)) return *v;
          }
          return def;
        };
        auto get_str = [&](const char* k, const std::string& def) {
          auto it = args->find(flutter::EncodableValue(k));
          if (it != args->end()) {
            if (auto* v = std::get_if<std::string>(&it->second)) return *v;
          }
          return def;
        };
        auto get_double = [&](const char* k, double def) {
          auto it = args->find(flutter::EncodableValue(k));
          if (it != args->end()) {
            if (auto* v = std::get_if<double>(&it->second)) return *v;
            if (auto* vi = std::get_if<int>(&it->second)) return static_cast<double>(*vi);
          }
          return def;
        };
        auto get_int = [&](const char* k, int64_t def) {
          auto it = args->find(flutter::EncodableValue(k));
          if (it != args->end()) {
            if (auto* v = std::get_if<int64_t>(&it->second)) return *v;
            if (auto* vi = std::get_if<int>(&it->second)) return static_cast<int64_t>(*vi);
          }
          return def;
        };

        enabled_ = get_bool("enabled", enabled_);
        position_mode_ = get_str("position", position_mode_);
        custom_x_norm_ = get_double("customX", custom_x_norm_);
        accent_argb_ = static_cast<uint32_t>(get_int("accentColor", static_cast<int64_t>(accent_argb_)));
      }

      if (enabled_) {
        EnsureMiniWindow();
        RepositionWindow();
      } else {
        DestroyMiniWindow();
      }
      result->Success(flutter::EncodableValue(true));
      return;
    }

    if (call.method_name() == "updateState") {
      if (args) {
        auto it_t = args->find(flutter::EncodableValue("title"));
        if (it_t != args->end()) {
          if (auto* s = std::get_if<std::string>(&it_t->second)) {
            title_ = s->empty() ? L"ArgonMusic" : Utf8ToWide(*s);
          }
        }
        auto it_a = args->find(flutter::EncodableValue("artist"));
        if (it_a != args->end()) {
          if (auto* s = std::get_if<std::string>(&it_a->second)) {
            artist_ = Utf8ToWide(*s);
          }
        }
        auto it_p = args->find(flutter::EncodableValue("isPlaying"));
        if (it_p != args->end()) {
          if (auto* b = std::get_if<bool>(&it_p->second)) is_playing_ = *b;
        }
        auto it_pos = args->find(flutter::EncodableValue("positionMs"));
        if (it_pos != args->end()) {
          if (auto* v = std::get_if<int64_t>(&it_pos->second)) position_ms_ = *v;
          else if (auto* vi = std::get_if<int>(&it_pos->second)) position_ms_ = *vi;
        }
        auto it_dur = args->find(flutter::EncodableValue("durationMs"));
        if (it_dur != args->end()) {
          if (auto* v = std::get_if<int64_t>(&it_dur->second)) duration_ms_ = *v;
          else if (auto* vi = std::get_if<int>(&it_dur->second)) duration_ms_ = *vi;
        }
        auto it_ck = args->find(flutter::EncodableValue("coverKey"));
        auto it_cb = args->find(flutter::EncodableValue("coverBytes"));
        if (it_ck != args->end()) {
          if (auto* s = std::get_if<std::string>(&it_ck->second)) {
            if (*s != cover_key_) {
              cover_key_ = *s;
              if (it_cb != args->end()) {
                if (auto* vec = std::get_if<std::vector<uint8_t>>(&it_cb->second)) {
                  UpdateCoverFromBytes(*vec);
                }
              } else if (cover_key_.empty()) {
                cover_bmp_.reset();
              }
            } else if (!cover_bmp_ && it_cb != args->end()) {
              if (auto* vec = std::get_if<std::vector<uint8_t>>(&it_cb->second)) {
                UpdateCoverFromBytes(*vec);
              }
            }
          }
        }
      }
      if (enabled_ && hwnd_) {
        Render();
      }
      result->Success(flutter::EncodableValue(true));
      return;
    }

    result->NotImplemented();
  }

  static LRESULT CALLBACK StaticWndProc(HWND hwnd, UINT msg, WPARAM wparam, LPARAM lparam) {
    WindowsTaskbarMiniPlayer* self = nullptr;
    if (msg == WM_NCCREATE) {
      auto* cs = reinterpret_cast<CREATESTRUCTW*>(lparam);
      self = reinterpret_cast<WindowsTaskbarMiniPlayer*>(cs->lpCreateParams);
      SetWindowLongPtrW(hwnd, GWLP_USERDATA, reinterpret_cast<LONG_PTR>(self));
    } else {
      self = reinterpret_cast<WindowsTaskbarMiniPlayer*>(GetWindowLongPtrW(hwnd, GWLP_USERDATA));
    }
    if (self) return self->WndProc(hwnd, msg, wparam, lparam);
    return DefWindowProcW(hwnd, msg, wparam, lparam);
  }

  LRESULT WndProc(HWND hwnd, UINT msg, WPARAM wparam, LPARAM lparam) {
    switch (msg) {
      case WM_MOUSEACTIVATE:
        return MA_NOACTIVATE;

      case WM_TIMER:
        if (wparam == kZOrderTimerId && enabled_ && hwnd_) {
          // Keep docked cleanly on top of taskbar without stealing focus
          SetWindowPos(hwnd_, HWND_TOPMOST, 0, 0, 0, 0,
                       SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
        }
        return 0;

      case WM_MOUSEMOVE: {
        int x = GET_X_LPARAM(lparam);
        int y = GET_Y_LPARAM(lparam);
        if (!tracking_mouse_) {
          TRACKMOUSEEVENT tme{};
          tme.cbSize = sizeof(TRACKMOUSEEVENT);
          tme.dwFlags = TME_LEAVE;
          tme.hwndTrack = hwnd;
          TrackMouseEvent(&tme);
          tracking_mouse_ = true;
        }
        if (dragging_) {
          POINT cur{};
          GetCursorPos(&cur);
          int dx = cur.x - drag_start_cursor_.x;
          if (std::abs(dx) > 3) did_drag_move_ = true;
          RECT tray = GetTaskbarRect();
          RECT wr{};
          GetWindowRect(hwnd, &wr);
          int w = wr.right - wr.left;
          int h = wr.bottom - wr.top;
          int min_x = static_cast<int>(tray.left) + 8;
          int max_x = std::max(min_x, static_cast<int>(tray.right) - w - 8);
          int new_x = std::clamp(drag_start_win_x_ + dx, min_x, max_x);
          int new_y = static_cast<int>(tray.top) + (static_cast<int>(tray.bottom - tray.top) - h) / 2;
          SetWindowPos(hwnd, HWND_TOPMOST, new_x, new_y, w, h, SWP_NOACTIVATE);
          return 0;
        }
        int hit = HitTestButton(x, y);
        if (hit != hovered_btn_) {
          hovered_btn_ = hit;
          Render();
        }
        return 0;
      }

      case WM_MOUSELEAVE:
        tracking_mouse_ = false;
        if (hovered_btn_ != -1) {
          hovered_btn_ = -1;
          Render();
        }
        return 0;

      case WM_LBUTTONDOWN: {
        int x = GET_X_LPARAM(lparam);
        int y = GET_Y_LPARAM(lparam);
        int hit = HitTestButton(x, y);
        if (hit >= 0) {
          if (channel_) {
            if (hit == 0) channel_->InvokeMethod("onPrevious", nullptr);
            else if (hit == 1) channel_->InvokeMethod("onPlayPause", nullptr);
            else if (hit == 2) channel_->InvokeMethod("onNext", nullptr);
          }
          return 0;
        }
        // Check interactive duration bar seek click along bottom edge
        if (y >= height_ - 10 && duration_ms_ > 0 && x >= 10 && x <= width_ - 10) {
          double frac = static_cast<double>(x - 10) / static_cast<double>(std::max(1, width_ - 20));
          int64_t seek_ms = static_cast<int64_t>(std::round(std::clamp(frac, 0.0, 1.0) * duration_ms_));
          if (channel_) {
            channel_->InvokeMethod("onSeekTo", std::make_unique<flutter::EncodableValue>(seek_ms));
          }
          return 0;
        }
        // Begin horizontal drag anywhere along the taskbar!
        dragging_ = true;
        did_drag_move_ = false;
        GetCursorPos(&drag_start_cursor_);
        RECT wr{};
        GetWindowRect(hwnd, &wr);
        drag_start_win_x_ = wr.left;
        SetCapture(hwnd);
        return 0;
      }

      case WM_LBUTTONUP: {
        if (dragging_) {
          dragging_ = false;
          ReleaseCapture();
          if (did_drag_move_) {
            RECT tray = GetTaskbarRect();
            RECT wr{};
            GetWindowRect(hwnd, &wr);
            int w = wr.right - wr.left;
            int min_x = static_cast<int>(tray.left) + 8;
            int max_x = std::max(min_x, static_cast<int>(tray.right) - w - 8);
            int span = std::max(1, max_x - min_x);
            custom_x_norm_ = std::clamp(static_cast<double>(wr.left - min_x) / static_cast<double>(span), 0.0, 1.0);
            position_mode_ = "custom";
            if (channel_) {
              channel_->InvokeMethod(
                  "onPositionChanged",
                  std::make_unique<flutter::EncodableValue>(custom_x_norm_));
            }
          } else {
            // Single click on album art or title opens the sleek Expanded Now Playing view!
            if (main_hwnd_ && IsWindow(main_hwnd_)) {
              if (IsIconic(main_hwnd_)) ShowWindow(main_hwnd_, SW_RESTORE);
              ShowWindow(main_hwnd_, SW_SHOW);
              SetForegroundWindow(main_hwnd_);
            }
            if (channel_) {
              channel_->InvokeMethod("onOpenExpandedPlayer", nullptr);
            }
          }
        }
        return 0;
      }

      case WM_LBUTTONDBLCLK: {
        // Double-click title area to bring ArgonMusic to front
        if (main_hwnd_ && IsWindow(main_hwnd_)) {
          if (IsIconic(main_hwnd_)) ShowWindow(main_hwnd_, SW_RESTORE);
          ShowWindow(main_hwnd_, SW_SHOW);
          SetForegroundWindow(main_hwnd_);
        }
        return 0;
      }

      default:
        return DefWindowProcW(hwnd, msg, wparam, lparam);
    }
  }
};

#endif  // RUNNER_WINDOWS_TASKBAR_MINIPLAYER_H_
