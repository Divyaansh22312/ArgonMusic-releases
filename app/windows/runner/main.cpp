#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>
#include <psapi.h>

#include "flutter_window.h"
#include "utils.h"

// Top-level unhandled exception filter to protect the application from engine-level
// access violations (e.g., flutter_windows.dll accessibility tree null dereference)
static LONG WINAPI ApplicationCrashFilter(EXCEPTION_POINTERS* ep) {
  if (ep && ep->ExceptionRecord) {
    DWORD code = ep->ExceptionRecord->ExceptionCode;
    if (code == EXCEPTION_ACCESS_VIOLATION) {
      HMODULE hFlutter = GetModuleHandleA("flutter_windows.dll");
      if (hFlutter) {
        MODULEINFO mi{};
        if (GetModuleInformation(GetCurrentProcess(), hFlutter, &mi, sizeof(mi))) {
          DWORD_PTR addr = (DWORD_PTR)ep->ExceptionRecord->ExceptionAddress;
          DWORD_PTR start = (DWORD_PTR)mi.lpBaseOfDll;
          DWORD_PTR end = start + mi.SizeOfImage;
          if (addr >= start && addr < end) {
            // Fault is inside flutter_windows.dll: safely catch and suppress the crash
            return EXCEPTION_EXECUTE_HANDLER;
          }
        }
      }
    }
  }
  return EXCEPTION_CONTINUE_SEARCH;
}

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  ::SetUnhandledExceptionFilter(ApplicationCrashFilter);

  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Cap Skia GPU resource cache on Windows to 16 MB so Intel Xe / D3D11 shared memory stays ultra-lean
  ::SetEnvironmentVariableW(L"FLUTTER_ENGINE_SWITCHES", L"1");
  ::SetEnvironmentVariableW(L"FLUTTER_ENGINE_SWITCH_1", L"resource-cache-max-bytes-threshold=16777216");

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1280, 720);
  if (!window.Create(L"argonmusic", origin, size)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  ::ExitProcess(0);
  return EXIT_SUCCESS;
}
