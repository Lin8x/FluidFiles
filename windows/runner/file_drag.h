#ifndef RUNNER_FILE_DRAG_H_
#define RUNNER_FILE_DRAG_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <windows.h>

#include <memory>
#include <string>
#include <vector>

class FileDropTarget;

// Dragging files between FluidFiles and other apps, both ways, over the "fluidtransfer/drag"
// channel (the same one as on Linux and macOS).
class FileDrag {
 public:
  // |window| is the app's top-level window, |view| the Flutter view inside it.
  FileDrag(flutter::BinaryMessenger* messenger, HWND window, HWND view);
  ~FileDrag();

  // Starts a drag Dart asked for. Returns true when the message was for this.
  bool HandleMessage(UINT message);

 private:
  using Result = std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>;

  // Runs until the files are dropped or the drag is given up.
  bool Run(const std::vector<std::wstring>& paths);

  HWND window_;
  HWND view_;
  std::shared_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
  FileDropTarget* target_ = nullptr;
  std::vector<std::wstring> paths_;
  Result result_;
};

#endif  // RUNNER_FILE_DRAG_H_
