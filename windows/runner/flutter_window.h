// [INPUT]: Flutter 项目和 Windows 原生窗口句柄。
// [OUTPUT]: 游戏宿主、置顶状态窗、竖屏与系统拖动通道。
// [POS]: 分别保存进入竖屏和置顶前的窗口位置及样式。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>

#include <memory>
#include <optional>

#include "win32_window.h"

// A window that does nothing but host a Flutter view.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  explicit FlutterWindow(const flutter::DartProject& project);
  virtual ~FlutterWindow();

 protected:
  // Win32Window:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  bool SetPortrait(bool enabled);
  bool SetMini(bool enabled);

  struct WideWindow {
    WINDOWPLACEMENT placement{};
    LONG_PTR style = 0;
    bool topmost = false;
  };
  std::optional<WideWindow> wide_window_;
  std::optional<WideWindow> mini_window_;
  // The project to run.
  flutter::DartProject project_;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> window_channel_;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
