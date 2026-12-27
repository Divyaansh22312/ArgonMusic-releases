#include "flutter_window.h"

#include <optional>

#include "flutter/generated_plugin_registrant.h"
#include "windows_desktop_widget.h"
#include "windows_mic_capture.h"
#include "windows_taskbar_integration.h"
#include "windows_taskbar_miniplayer.h"

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  WindowsTaskbarIntegration::Instance().Initialize(GetHandle(), flutter_controller_->engine()->messenger());
  WindowsTaskbarMiniPlayer::Instance().Initialize(flutter_controller_->engine()->messenger(), GetHandle());
  WindowsDesktopWidget::Instance().Initialize(flutter_controller_->engine()->messenger(), GetHandle());
  WindowsMicCapture::Instance().Initialize(flutter_controller_->engine()->messenger(), GetHandle());

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // One-shot startup memory trim (T+9s): after GPU D3D11/ANGLE shaders finish
  // compiling on first frames, reclaim dead compiler working set pages immediately.
  SetTimer(GetHandle(), 0x5456, 9000, [](HWND h, UINT, UINT_PTR id, DWORD) {
    KillTimer(h, id);
    ::SetProcessWorkingSetSize(::GetCurrentProcess(), static_cast<SIZE_T>(-1),
                               static_cast<SIZE_T>(-1));
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  WindowsMicCapture::Instance().Destroy();
  WindowsDesktopWidget::Instance().Destroy();
  WindowsTaskbarMiniPlayer::Instance().Destroy();
  WindowsTaskbarIntegration::Instance().Destroy();
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  if (message == WM_GETOBJECT) {
    return 0;
  }

  if (WindowsMicCapture::Instance().HandleWindowMessage(hwnd, message, wparam, lparam)) {
    return 0;
  }

  if (WindowsTaskbarIntegration::Instance().HandleWindowMessage(hwnd, message, wparam, lparam)) {
    return 0;
  }

  if (message == WM_CLOSE) {
    // Clear session marker immediately on normal window close so relaunch never
    // shows a false crash report even if Dart teardown hits the 1.8s fallback.
    ::DeleteFileW(L"logs\\.session_active");
    // 1.8-second fallback timer ensures process NEVER hangs if Dart or a plugin is slow/deadlocked
    SetTimer(hwnd, 0x5455, 1800, [](HWND h, UINT, UINT_PTR id, DWORD) {
      KillTimer(h, id);
      DestroyWindow(h);
      ::ExitProcess(0);
    });
  }

  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    // Guard against engine-level access violation (0xC0000005) in flutter_windows.dll
    // during WM_ACTIVATE, focus transitions, and window resizing on Windows builds 26100+ / 26200+
    __try {
      std::optional<LRESULT> result =
          flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                        lparam);
      if (result) {
        return *result;
      }
    } __except (EXCEPTION_EXECUTE_HANDLER) {
      // Caught structured exception in flutter_windows.dll safely without aborting the process
    }
  }

  switch (message) {
    case WM_SIZE:
      if (wparam == SIZE_MINIMIZED) {
        // Trim physical working set cleanly when minimized so background playback
        // uses minimal RAM instead of holding transient GPU/Dart pages.
        ::SetProcessWorkingSetSize(::GetCurrentProcess(), static_cast<SIZE_T>(-1),
                                   static_cast<SIZE_T>(-1));
      }
      break;
    case WM_FONTCHANGE:
      if (flutter_controller_ && flutter_controller_->engine()) {
        __try {
          flutter_controller_->engine()->ReloadSystemFonts();
        } __except (EXCEPTION_EXECUTE_HANDLER) {
        }
      }
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
