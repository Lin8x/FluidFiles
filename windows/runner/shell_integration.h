#ifndef RUNNER_SHELL_INTEGRATION_H_
#define RUNNER_SHELL_INTEGRATION_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <shlobj.h>
#include <windows.h>
#include <wrl/client.h>

#include <functional>
#include <memory>
#include <optional>
#include <string>
#include <vector>

// Explorer's own menus and windows for FluidFiles: the real right-click menu, the Properties
// window, and the apps that open a file. Answers the "fluidtransfer/shell" channel.
class ShellIntegration {
 public:
  // |window| is the app's top-level window, |view| the Flutter view inside it.
  ShellIntegration(flutter::BinaryMessenger* messenger, HWND window, HWND view);
  ~ShellIntegration();

  // Gives the open menu the messages it draws its submenus with. Returns a value when the
  // message was handled.
  std::optional<LRESULT> HandleMessage(UINT message, WPARAM wparam,
                                       LPARAM lparam);

 private:
  using Result = std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>;

  struct MenuRequest {
    std::vector<std::wstring> paths;
    std::wstring dir;
    int x = 0;
    int y = 0;
    bool extended = false;
    Result result;
  };

  // Runs |work| on a thread of its own, and answers Dart once it's done.
  void InBackground(Result result, std::function<flutter::EncodableValue()> work);

  void OnCall(const flutter::MethodCall<flutter::EncodableValue>& call,
              Result result);

  // Shows the menu and returns the verb the app has to run itself ("rename"), or "".
  // No value when Explorer has no menu for these files.
  std::optional<std::string> ShowMenu(const MenuRequest& request);
  bool ShowProperties(const std::vector<std::wstring>& paths);

  HWND window_;
  HWND view_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
  std::unique_ptr<MenuRequest> pending_;
  Microsoft::WRL::ComPtr<IContextMenu2> menu2_;
  Microsoft::WRL::ComPtr<IContextMenu3> menu3_;
};

#endif  // RUNNER_SHELL_INTEGRATION_H_
