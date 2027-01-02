#include "window_frame.h"

#include <commctrl.h>
#include <dwmapi.h>
#include <flutter/standard_method_codec.h>
#include <windowsx.h>

#include <string>

namespace {

using flutter::EncodableMap;
using flutter::EncodableValue;

// Alt+Space from any program: quick search.
constexpr int kHotKey = 1;

bool IsOn(const EncodableValue* args) {
  const auto* map = args == nullptr ? nullptr : std::get_if<EncodableMap>(args);
  if (map == nullptr) return false;
  const auto it = map->find(EncodableValue("on"));
  const auto* on = it == map->end() ? nullptr : std::get_if<bool>(&it->second);
  return on != nullptr && *on;
}

bool WantsSystem(const EncodableValue* args) {
  const auto* map = args == nullptr ? nullptr : std::get_if<EncodableMap>(args);
  if (map == nullptr) return false;
  const auto it = map->find(EncodableValue("frame"));
  if (it == map->end()) return false;
  const auto* frame = std::get_if<std::string>(&it->second);
  return frame != nullptr && *frame == "system";
}

}  // namespace

WindowFrame::WindowFrame(flutter::BinaryMessenger* messenger, HWND window, HWND view)
    : window_(window), view_(view) {
  channel_ = std::make_unique<flutter::MethodChannel<EncodableValue>>(
      messenger, "fluidtransfer/window", &flutter::StandardMethodCodec::GetInstance());
  channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<EncodableValue>> result) {
        const std::string& method = call.method_name();
        if (method == "hello") {
          SetOwn(!WantsSystem(call.arguments()));
          result->Success(Describe());
        } else if (method == "frame") {
          SetOwn(!WantsSystem(call.arguments()));
          Tell();
          result->Success(EncodableValue(false));
        } else if (method == "hotkey") {
          UnregisterHotKey(window_, kHotKey);
          result->Success(EncodableValue(
              !IsOn(call.arguments()) ||
              RegisterHotKey(window_, kHotKey, MOD_ALT | MOD_NOREPEAT, VK_SPACE) != 0));
        } else if (method == "move") {
          Move();
          result->Success();
        } else if (method == "minimize") {
          ShowWindow(window_, SW_MINIMIZE);
          result->Success();
        } else if (method == "maximize") {
          ShowWindow(window_, IsZoomed(window_) ? SW_RESTORE : SW_MAXIMIZE);
          result->Success();
        } else if (method == "close") {
          PostMessage(window_, WM_CLOSE, 0, 0);
          result->Success();
        } else {
          result->NotImplemented();
        }
      });
  SetWindowSubclass(view_, ViewProc, 1, reinterpret_cast<DWORD_PTR>(this));
}

WindowFrame::~WindowFrame() {
  UnregisterHotKey(window_, kHotKey);
  RemoveWindowSubclass(view_, ViewProc, 1);
}

void WindowFrame::SetOwn(bool own) {
  if (own == own_) return;
  own_ = own;
  // A line of the real frame keeps the window's shadow.
  const MARGINS margins = {0, 0, own ? 1 : 0, 0};
  DwmExtendFrameIntoClientArea(window_, &margins);
  SetWindowPos(window_, nullptr, 0, 0, 0, 0,
               SWP_FRAMECHANGED | SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE);
}

void WindowFrame::Move() {
  const int button = GetSystemMetrics(SM_SWAPBUTTON) ? VK_RBUTTON : VK_LBUTTON;
  if ((GetAsyncKeyState(button) & 0x8000) == 0) return;
  POINT at;
  GetCursorPos(&at);
  POINT in = at;
  ScreenToClient(view_, &in);
  // Windows keeps the button's release to itself from here on, so the view gets one now.
  PostMessage(view_, WM_LBUTTONUP, 0, MAKELPARAM(in.x, in.y));
  PostMessage(window_, WM_NCLBUTTONDOWN, HTCAPTION, MAKELPARAM(at.x, at.y));
}

EncodableValue WindowFrame::Describe() const {
  return EncodableValue(EncodableMap{
      {EncodableValue("frame"), EncodableValue(own_ ? "app" : "system")},
      {EncodableValue("maximized"), EncodableValue(IsZoomed(window_) != 0)},
      {EncodableValue("active"), EncodableValue(active_)},
      {EncodableValue("seeThrough"), EncodableValue(false)},
  });
}

void WindowFrame::Tell() {
  channel_->InvokeMethod("state", std::make_unique<EncodableValue>(Describe()));
}

int WindowFrame::Edge() const {
  const UINT dpi = GetDpiForWindow(window_);
  return GetSystemMetricsForDpi(SM_CYSIZEFRAME, dpi) +
         GetSystemMetricsForDpi(SM_CXPADDEDBORDER, dpi);
}

bool WindowFrame::OnTopEdge(LPARAM lparam) const {
  if (!own_ || IsZoomed(window_)) return false;
  RECT rect;
  GetWindowRect(window_, &rect);
  const int y = GET_Y_LPARAM(lparam);
  return y >= rect.top && y < rect.top + Edge();
}

// The view covers the top edge, so it lets the window underneath answer there.
LRESULT CALLBACK WindowFrame::ViewProc(HWND view, UINT message, WPARAM wparam, LPARAM lparam,
                                       UINT_PTR id, DWORD_PTR self) {
  if (message == WM_NCHITTEST && reinterpret_cast<WindowFrame*>(self)->OnTopEdge(lparam)) {
    return HTTRANSPARENT;
  }
  return DefSubclassProc(view, message, wparam, lparam);
}

std::optional<LRESULT> WindowFrame::HandleMessage(UINT message, WPARAM wparam, LPARAM lparam) {
  switch (message) {
    case WM_NCCALCSIZE: {
      if (!own_ || !wparam) return std::nullopt;
      // The usual frame, without the title bar at the top.
      auto* params = reinterpret_cast<NCCALCSIZE_PARAMS*>(lparam);
      const LONG top = params->rgrc[0].top;
      const LRESULT result = DefWindowProc(window_, message, wparam, lparam);
      if (result != 0) return result;
      // A maximized window reaches past the edges of the screen by its frame.
      params->rgrc[0].top = top + (IsZoomed(window_) ? Edge() : 0);
      return 0;
    }
    case WM_NCHITTEST: {
      if (!OnTopEdge(lparam)) return std::nullopt;
      RECT rect;
      GetWindowRect(window_, &rect);
      const int x = GET_X_LPARAM(lparam), corner = Edge() * 2;
      if (x < rect.left + corner) return HTTOPLEFT;
      if (x >= rect.right - corner) return HTTOPRIGHT;
      return HTTOP;
    }
    case WM_GETMINMAXINFO: {
      const UINT dpi = GetDpiForWindow(window_);
      auto* info = reinterpret_cast<MINMAXINFO*>(lparam);
      info->ptMinTrackSize = {MulDiv(320, dpi, 96), MulDiv(240, dpi, 96)};
      return std::nullopt;
    }
    case WM_HOTKEY:
      if (wparam != kHotKey) return std::nullopt;
      if (IsIconic(window_)) ShowWindow(window_, SW_RESTORE);
      SetForegroundWindow(window_);
      SetFocus(view_);
      channel_->InvokeMethod("hotkey", nullptr);
      return 0;
    case WM_SIZE:
      if (wparam != SIZE_MINIMIZED) Tell();
      return std::nullopt;
    case WM_ACTIVATE:
      active_ = LOWORD(wparam) != WA_INACTIVE;
      Tell();
      return std::nullopt;
  }
  return std::nullopt;
}
