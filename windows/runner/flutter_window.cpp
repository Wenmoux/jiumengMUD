// [INPUT]: Win32 工作区、显示器 DPI 和 Dart 的竖屏切换请求。
// [OUTPUT]: 竖屏、系统置顶状态窗、已安装构建号和窗口恢复。
// [POS]: Flutter 只决定房间布局，原生宿主决定窗口边界。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

#include "flutter_window.h"

#include <flutter/standard_method_codec.h>

#include <algorithm>

#include "flutter/generated_plugin_registrant.h"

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
  window_channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      flutter_controller_->engine()->messenger(), "jiumeng/window",
      &flutter::StandardMethodCodec::GetInstance());
  window_channel_->SetMethodCallHandler([this](const auto& call, auto result) {
    if (call.method_name() == "installedBuild") {
      result->Success(flutter::EncodableValue(FLUTTER_VERSION_BUILD));
      return;
    }
    if (call.method_name() == "setMini") {
      const auto* enabled = std::get_if<bool>(call.arguments());
      if (enabled && SetMini(*enabled)) result->Success(flutter::EncodableValue(true));
      else result->Error("mini_window_failed", "无法切换置顶状态窗");
      return;
    }
    if (call.method_name() == "startPortraitDrag") {
      const auto* resize = std::get_if<bool>(call.arguments());
      if (wide_window_ && resize && (GetKeyState(VK_LBUTTON) & 0x8000)) {
        // 交给 Win32 捕获鼠标；Flutter 视图移动时无需继续接收手势。
        ReleaseCapture();
        PostMessage(GetHandle(), WM_SYSCOMMAND,
                    *resize ? (SC_SIZE | WMSZ_BOTTOMRIGHT) : (SC_MOVE | HTCAPTION), 0);
      }
      result->Success();
      return;
    }
    if (call.method_name() != "setPortrait") {
      result->NotImplemented();
      return;
    }
    const auto* enabled = std::get_if<bool>(call.arguments());
    if (!enabled) {
      result->Error("invalid_argument");
      return;
    }
    if (SetPortrait(*enabled)) {
      result->Success();
    } else {
      result->Error("window_resize_failed");
    }
  });

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  window_channel_.reset();
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

bool FlutterWindow::SetPortrait(bool enabled) {
  if (mini_window_ && !SetMini(false)) return false;
  if (enabled == wide_window_.has_value()) return true;
  const HWND hwnd = GetHandle();
  constexpr UINT flags = SWP_NOZORDER | SWP_NOACTIVATE | SWP_FRAMECHANGED;
  if (!enabled) {
    const auto saved = *wide_window_;
    wide_window_.reset();
    SetWindowLongPtr(hwnd, GWL_STYLE, saved.style);
    const bool restored = SetWindowPlacement(hwnd, &saved.placement) != FALSE;
    SetWindowPos(hwnd, nullptr, 0, 0, 0, 0, flags | SWP_NOMOVE | SWP_NOSIZE);
    return restored;
  }

  WideWindow saved;
  saved.placement.length = sizeof(saved.placement);
  MONITORINFO monitor{};
  monitor.cbSize = sizeof(monitor);
  RECT previous{};
  if (!GetWindowPlacement(hwnd, &saved.placement) ||
      !GetMonitorInfo(MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST), &monitor) ||
      !GetWindowRect(hwnd, &previous)) {
    return false;
  }
  // 竖屏模拟手机端，不显示 Windows 外框。宽屏切回时恢复原样式。
  saved.style = GetWindowLongPtr(hwnd, GWL_STYLE) & ~(WS_MAXIMIZE | WS_MINIMIZE);
  const auto style = saved.style &
      ~(WS_CAPTION | WS_MAXIMIZEBOX | WS_MINIMIZEBOX);
  const auto dpi = GetDpiForWindow(hwnd);
  RECT desired{0, 0, MulDiv(390, dpi, 96), MulDiv(760, dpi, 96)};
  if (IsZoomed(hwnd) || IsIconic(hwnd)) ShowWindow(hwnd, SW_RESTORE);
  SetWindowLongPtr(hwnd, GWL_STYLE, style);
  const RECT work = monitor.rcWork;
  const LONG width = std::min(desired.right - desired.left, work.right - work.left);
  const LONG height = std::min(desired.bottom - desired.top, work.bottom - work.top);
  const LONG x = std::clamp((previous.left + previous.right - width) / 2,
                            work.left, work.right - width);
  const LONG y = std::clamp(previous.top, work.top, work.bottom - height);
  wide_window_ = saved;
  if (SetWindowPos(hwnd, nullptr, x, y, width, height, flags)) return true;
  SetPortrait(false);
  return false;
}

bool FlutterWindow::SetMini(bool enabled) {
  if (enabled == mini_window_.has_value()) return true;
  const HWND hwnd = GetHandle();
  constexpr UINT flags = SWP_NOACTIVATE | SWP_FRAMECHANGED;
  if (!enabled) {
    const auto saved = *mini_window_;
    SetWindowLongPtr(hwnd, GWL_STYLE, saved.style);
    if (!SetWindowPlacement(hwnd, &saved.placement) ||
        !SetWindowPos(hwnd, saved.topmost ? HWND_TOPMOST : HWND_NOTOPMOST, 0, 0, 0, 0, flags | SWP_NOMOVE | SWP_NOSIZE)) return false;
    mini_window_.reset();
    return true;
  }
  WideWindow saved;
  saved.placement.length = sizeof(saved.placement);
  MONITORINFO monitor{};
  monitor.cbSize = sizeof(monitor);
  if (!GetWindowPlacement(hwnd, &saved.placement) || !GetMonitorInfo(MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST), &monitor)) return false;
  saved.style = GetWindowLongPtr(hwnd, GWL_STYLE) & ~(WS_MAXIMIZE | WS_MINIMIZE);
  saved.topmost = (GetWindowLongPtr(hwnd, GWL_EXSTYLE) & WS_EX_TOPMOST) != 0;
  if (IsZoomed(hwnd) || IsIconic(hwnd)) ShowWindow(hwnd, SW_RESTORE);
  mini_window_ = saved;
  SetWindowLongPtr(hwnd, GWL_STYLE, (saved.style | WS_CAPTION | WS_SYSMENU) & ~(WS_MAXIMIZEBOX | WS_MINIMIZEBOX));
  const UINT dpi = GetDpiForWindow(hwnd);
  const RECT work = monitor.rcWork;
  const LONG width = std::min<LONG>(MulDiv(336, dpi, 96), work.right - work.left);
  const LONG height = std::min<LONG>(MulDiv(216, dpi, 96), work.bottom - work.top);
  if (SetWindowPos(hwnd, HWND_TOPMOST, work.right-width, work.bottom-height, width, height, flags)) return true;
  SetMini(false);
  return false;
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  if (message == WM_CLOSE && mini_window_ && SetMini(false)) {
    window_channel_->InvokeMethod("pipChanged", std::make_unique<flutter::EncodableValue>(false));
    return 0;
  }
  if (message == WM_NCCALCSIZE && wide_window_ && !mini_window_) return 0;
  if (message == WM_GETMINMAXINFO && wide_window_ && !mini_window_) {
    auto* limits = reinterpret_cast<MINMAXINFO*>(lparam);
    const auto dpi = GetDpiForWindow(hwnd);
    limits->ptMinTrackSize = {MulDiv(320, dpi, 96), MulDiv(568, dpi, 96)};
    return 0;
  }
  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
