#include "flutter_window.h"

#include <optional>
#include <dwmapi.h>
#include <flutter/standard_method_codec.h>
#include <flutter/method_result_functions.h>

#include "flutter/generated_plugin_registrant.h"

namespace {
// The smallest window the layout is designed for, in logical pixels.
constexpr int kMinWindowWidth = 560;
constexpr int kMinWindowHeight = 440;

}  // namespace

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
  lifecycle_channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      flutter_controller_->engine()->messenger(), "markbit/lifecycle",
      &flutter::StandardMethodCodec::GetInstance());
  lifecycle_channel_->SetMethodCallHandler([this](const auto& call, auto result) {
    if (call.method_name() == "ready") { close_ready_ = true; result->Success(); }
    else result->NotImplemented();
  });
  SetChildContent(flutter_controller_->view()->GetNativeWindow());
  theme_channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      flutter_controller_->engine()->messenger(), "markbit/window_theme",
      &flutter::StandardMethodCodec::GetInstance());
  theme_channel_->SetMethodCallHandler([this](const auto& call, auto result) {
    if (call.method_name() == "setTitle") {
      const auto* title = std::get_if<std::string>(call.arguments());
      if (!title) { result->Error("arguments", "Expected a title"); return; }
      const int length = MultiByteToWideChar(CP_UTF8, 0, title->c_str(), -1, nullptr, 0);
      std::wstring wide(length > 0 ? length : 1, L'\0');
      if (length > 0) MultiByteToWideChar(CP_UTF8, 0, title->c_str(), -1, wide.data(), length);
      SetWindowText(GetHandle(), wide.c_str());
      result->Success();
      return;
    }
    if (call.method_name() != "setTheme") { result->NotImplemented(); return; }
    const auto* args = std::get_if<flutter::EncodableMap>(call.arguments());
    if (!args) { result->Error("arguments", "Expected theme colors"); return; }
    auto color = [args](const char* key, COLORREF fallback) {
      const auto entry = args->find(flutter::EncodableValue(key));
      if (entry == args->end()) return fallback;
      int64_t value = 0;
      if (const auto* value32 = std::get_if<int32_t>(&entry->second)) value = *value32;
      else if (const auto* value64 = std::get_if<int64_t>(&entry->second)) value = *value64;
      else return fallback;
      return RGB((value >> 16) & 255, (value >> 8) & 255, value & 255);
    };
    caption_color_ = color("background", caption_color_);
    text_color_ = color("foreground", text_color_);
    const auto dark = args->find(flutter::EncodableValue("dark"));
    if (dark != args->end()) {
      if (const auto* value = std::get_if<bool>(&dark->second)) dark_mode_ = *value;
    }
    has_theme_ = true;
    ApplyTheme();
    result->Success();
  });

  frame_channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      flutter_controller_->engine()->messenger(), "markbit/window_frame",
      &flutter::StandardMethodCodec::GetInstance());
  frame_channel_->SetMethodCallHandler([this](const auto& call, auto result) {
    const HWND hwnd = GetHandle();
    const auto& method = call.method_name();
    if (method == "setCustomFrame") {
      const auto* enabled = std::get_if<bool>(call.arguments());
      custom_frame_ = enabled && *enabled;
      // Recomputes the non-client area, so the system caption goes away.
      SetWindowPos(hwnd, nullptr, 0, 0, 0, 0,
                   SWP_FRAMECHANGED | SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER |
                       SWP_NOACTIVATE);
      last_maximized_ = IsZoomed(hwnd) != FALSE;
      result->Success(flutter::EncodableValue(custom_frame_));
      return;
    }
    if (method == "isMaximized") {
      result->Success(flutter::EncodableValue(IsZoomed(hwnd) != FALSE));
      return;
    }
    if (method == "minimize") {
      result->Success();
      ShowWindow(hwnd, SW_MINIMIZE);
      return;
    }
    if (method == "toggleMaximize") {
      result->Success();
      ShowWindow(hwnd, IsZoomed(hwnd) ? SW_RESTORE : SW_MAXIMIZE);
      return;
    }
    if (method == "close") {
      result->Success();
      PostMessage(hwnd, WM_CLOSE, 0, 0);
      return;
    }
    if (method == "startDrag" || method == "startResize") {
      WPARAM hit = HTCAPTION;
      if (method == "startResize") {
        const auto* edge = std::get_if<std::string>(call.arguments());
        hit = HTTOP;
        if (edge && *edge == "topLeft") hit = HTTOPLEFT;
        if (edge && *edge == "topRight") hit = HTTOPRIGHT;
      }
      result->Success();
      // Hands the pressed mouse button to Windows' own move/size loop.
      ReleaseCapture();
      SendMessage(hwnd, WM_NCLBUTTONDOWN, hit, 0);
      return;
    }
    result->NotImplemented();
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
  lifecycle_channel_ = nullptr;
  theme_channel_ = nullptr;
  frame_channel_ = nullptr;
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

void FlutterWindow::ApplyTheme() {
  const HWND hwnd = GetHandle();
  const MARGINS margins{0, 0, 1, 0};
  DwmExtendFrameIntoClientArea(hwnd, &margins);
  DwmSetWindowAttribute(hwnd, DWMWA_USE_IMMERSIVE_DARK_MODE, &dark_mode_, sizeof(dark_mode_));
  DwmSetWindowAttribute(hwnd, DWMWA_CAPTION_COLOR, &caption_color_, sizeof(caption_color_));
  DwmSetWindowAttribute(hwnd, DWMWA_TEXT_COLOR, &text_color_, sizeof(text_color_));
  DwmSetWindowAttribute(hwnd, DWMWA_BORDER_COLOR, &caption_color_, sizeof(caption_color_));
  RedrawWindow(hwnd, nullptr, nullptr, RDW_FRAME | RDW_INVALIDATE);
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // With a custom frame the client area starts at the top of the window;
  // the side and bottom resize borders stay as the system draws them.
  if (message == WM_NCCALCSIZE && wparam == TRUE && custom_frame_) {
    auto* params = reinterpret_cast<NCCALCSIZE_PARAMS*>(lparam);
    const LONG top = params->rgrc[0].top;
    const LRESULT handled = DefWindowProc(hwnd, message, wparam, lparam);
    if (handled != 0) return handled;
    params->rgrc[0].top = top;
    if (IsZoomed(hwnd)) {
      // A maximized window overhangs the screen by its frame; keep the
      // content on screen.
      const UINT dpi = GetDpiForWindow(hwnd);
      params->rgrc[0].top += GetSystemMetricsForDpi(SM_CYFRAME, dpi) +
                             GetSystemMetricsForDpi(SM_CXPADDEDBORDER, dpi);
    }
    return 0;
  }
  if (message == WM_CLOSE && close_ready_ && !close_approved_ && lifecycle_channel_) {
    if (close_pending_) return 0;
    close_pending_ = true;
    EnableWindow(hwnd, FALSE);
    lifecycle_channel_->InvokeMethod("requestClose", nullptr,
      std::make_unique<flutter::MethodResultFunctions<flutter::EncodableValue>>(
        [this, hwnd](const flutter::EncodableValue* result) {
          close_pending_ = false;
          if (result && std::get_if<bool>(result) && std::get<bool>(*result)) {
            close_approved_ = true;
            PostMessage(hwnd, WM_CLOSE, 0, 0);
          } else { EnableWindow(hwnd, TRUE); }
        },
        [this, hwnd](const std::string&, const std::string&, const flutter::EncodableValue*) {
          close_pending_ = false;
          EnableWindow(hwnd, TRUE);
        },
        [this, hwnd]() { close_pending_ = false; EnableWindow(hwnd, TRUE); }));
    return 0;
  }
  // Below this size the layout has no room left to adapt; stop the window
  // from being dragged smaller (logical pixels, scaled for the monitor DPI).
  if (message == WM_GETMINMAXINFO) {
    const UINT dpi = GetDpiForWindow(hwnd);
    auto* info = reinterpret_cast<MINMAXINFO*>(lparam);
    info->ptMinTrackSize.x = MulDiv(kMinWindowWidth, dpi, 96);
    info->ptMinTrackSize.y = MulDiv(kMinWindowHeight, dpi, 96);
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
      if (flutter_controller_ && flutter_controller_->engine()) {
        flutter_controller_->engine()->ReloadSystemFonts();
      }
      break;
  }

  const LRESULT result = Win32Window::MessageHandler(hwnd, message, wparam, lparam);
  if (message == WM_SIZE) NotifyMaximized();
  if (has_theme_ && (message == WM_SETTINGCHANGE || message == WM_THEMECHANGED ||
                    message == WM_DWMCOLORIZATIONCOLORCHANGED ||
                    message == WM_DWMCOMPOSITIONCHANGED)) ApplyTheme();
  return result;
}

void FlutterWindow::NotifyMaximized() {
  if (!frame_channel_ || !custom_frame_) return;
  const bool maximized = IsZoomed(GetHandle()) != FALSE;
  if (maximized == last_maximized_) return;
  last_maximized_ = maximized;
  frame_channel_->InvokeMethod(
      "maximizedChanged",
      std::make_unique<flutter::EncodableValue>(maximized));
}
