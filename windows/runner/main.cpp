#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include <algorithm>

#include "flutter_window.h"
#include "utils.h"

namespace {

// Ukuran jendela disesuaikan dengan area kerja monitor setelah window dibuat.
// Ini dilakukan dalam piksel fisik lewat SetWindowPos agar tidak bergantung
// pada penskalaan DPI internal `Win32Window::Create` (yang mengalikan ukuran
// dengan skala DPI dan bisa membuat window lebih besar dari layar pada
// konfigurasi 125%/150%, termasuk sesi Remote Desktop).
constexpr double kFillRatio = 0.92;

void FitToWorkArea(HWND window) {
  HMONITOR monitor = ::MonitorFromWindow(window, MONITOR_DEFAULTTOPRIMARY);
  MONITORINFO info{};
  info.cbSize = sizeof(MONITORINFO);
  if (!::GetMonitorInfo(monitor, &info)) {
    return;
  }

  const RECT work = info.rcWork;
  const int work_width = work.right - work.left;
  const int work_height = work.bottom - work.top;
  if (work_width <= 0 || work_height <= 0) {
    return;
  }

  const int width = std::min(static_cast<int>(work_width * kFillRatio), work_width);
  const int height = std::min(static_cast<int>(work_height * kFillRatio), work_height);
  const int x = work.left + (work_width - width) / 2;
  const int y = work.top + (work_height - height) / 2;

  ::SetWindowPos(window, nullptr, x, y, width, height,
                 SWP_NOZORDER | SWP_NOACTIVATE);
}

}  // namespace

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  Win32Window::Point origin(40, 40);
  Win32Window::Size size(1200, 760);
  if (!window.Create(L"Lensetek Edge AI Studio", origin, size)) {
    return EXIT_FAILURE;
  }
  FitToWorkArea(window.GetHandle());
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  return EXIT_SUCCESS;
}
