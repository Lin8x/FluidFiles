#ifndef RUNNER_WINDOW_FRAME_H_
#define RUNNER_WINDOW_FRAME_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <windows.h>

#include <memory>
#include <optional>

// The window's frame, over the "fluidtransfer/window" channel (the same one as on Linux and
// macOS). FluidFiles draws the window's buttons in its own bars, unless the person wants
// Windows' title bar. Windows keeps the edges to resize by, the shadow, and the round corners
// it has on Windows 11.
class WindowFrame {
 public:
  // |window| is the app's top-level window, |view| the Flutter view inside it.
  WindowFrame(flutter::BinaryMessenger* messenger, HWND window, HWND view);
  ~WindowFrame();

  // Returns a value when the message is answered here.
  std::optional<LRESULT> HandleMessage(UINT message, WPARAM wparam, LPARAM lparam);

 private:
  static LRESULT CALLBACK ViewProc(HWND view, UINT message, WPARAM wparam, LPARAM lparam,
                                   UINT_PTR id, DWORD_PTR self);

  void SetOwn(bool own);
  void Move();
  void Tell();
  flutter::EncodableValue Describe() const;

  // How thick the edge to resize by is.
  int Edge() const;

  // Whether a point on the screen is on the top edge, which the app's own bars cover.
  bool OnTopEdge(LPARAM lparam) const;

  HWND window_;
  HWND view_;
  bool own_ = false;
  bool active_ = true;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
};

#endif  // RUNNER_WINDOW_FRAME_H_
