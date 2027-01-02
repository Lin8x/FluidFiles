#include "shell_integration.h"

#include <flutter/standard_method_codec.h>
#include <windows.h>

#include <dbt.h>
#include <shellapi.h>
#include <shlwapi.h>
#include <shobjidl.h>

#include <algorithm>
#include <thread>
#include <utility>

#include "pdf_pages.h"
#include "utils.h"

using flutter::EncodableList;
using flutter::EncodableMap;
using flutter::EncodableValue;
using Microsoft::WRL::ComPtr;

namespace {

// Posted to the window so the menu opens from a clean message loop, not from inside the
// call Dart made.
constexpr UINT kShowMenu = WM_APP + 0x46;

// Posted when work on another thread is done: Dart is only answered from this one.
// 0x47 is file_drag.cpp's.
constexpr UINT kDone = WM_APP + 0x48;

struct Done {
  std::unique_ptr<flutter::MethodResult<EncodableValue>> result;
  EncodableValue value;
};

constexpr UINT kFirstCommand = 1;
constexpr UINT kLastCommand = 0x7FFF;

std::wstring Wide(const std::string& s) {
  if (s.empty()) return std::wstring();
  const int n = ::MultiByteToWideChar(CP_UTF8, 0, s.data(),
                                      static_cast<int>(s.size()), nullptr, 0);
  std::wstring out(static_cast<size_t>(n), L'\0');
  ::MultiByteToWideChar(CP_UTF8, 0, s.data(), static_cast<int>(s.size()),
                        out.data(), n);
  return out;
}

const EncodableValue* Find(const EncodableMap& map, const char* key) {
  const auto it = map.find(EncodableValue(std::string(key)));
  return it == map.end() ? nullptr : &it->second;
}

std::wstring Text(const EncodableMap& map, const char* key) {
  const EncodableValue* v = Find(map, key);
  const std::string* s = v ? std::get_if<std::string>(v) : nullptr;
  return s ? Wide(*s) : std::wstring();
}

int Number(const EncodableMap& map, const char* key) {
  const EncodableValue* v = Find(map, key);
  const int32_t* n = v ? std::get_if<int32_t>(v) : nullptr;
  return n ? static_cast<int>(*n) : 0;
}

bool Flag(const EncodableMap& map, const char* key) {
  const EncodableValue* v = Find(map, key);
  const bool* b = v ? std::get_if<bool>(v) : nullptr;
  return b && *b;
}

std::vector<std::wstring> Texts(const EncodableMap& map, const char* key) {
  std::vector<std::wstring> out;
  const EncodableValue* v = Find(map, key);
  const EncodableList* list = v ? std::get_if<EncodableList>(v) : nullptr;
  if (!list) return out;
  for (const EncodableValue& e : *list) {
    if (const std::string* s = std::get_if<std::string>(&e)) {
      out.push_back(Wide(*s));
    }
  }
  return out;
}

ComPtr<IShellItemArray> ItemsFor(const std::vector<std::wstring>& paths) {
  std::vector<PIDLIST_ABSOLUTE> ids;
  for (const std::wstring& path : paths) {
    PIDLIST_ABSOLUTE id = nullptr;
    if (SUCCEEDED(::SHParseDisplayName(path.c_str(), nullptr, &id, 0, nullptr))) {
      ids.push_back(id);
    }
  }
  ComPtr<IShellItemArray> items;
  if (!ids.empty()) {
    ::SHCreateShellItemArrayFromIDLists(
        static_cast<UINT>(ids.size()),
        const_cast<PCIDLIST_ABSOLUTE_ARRAY>(ids.data()), &items);
  }
  for (PIDLIST_ABSOLUTE id : ids) ::CoTaskMemFree(id);
  return items;
}

// The menu of a folder's empty space.
ComPtr<IContextMenu> BackgroundMenu(HWND window, const std::wstring& dir) {
  ComPtr<IContextMenu> menu;
  ComPtr<IShellItem> item;
  ComPtr<IShellFolder> folder;
  if (SUCCEEDED(::SHCreateItemFromParsingName(dir.c_str(), nullptr,
                                              IID_PPV_ARGS(&item))) &&
      SUCCEEDED(item->BindToHandler(nullptr, BHID_SFObject,
                                    IID_PPV_ARGS(&folder)))) {
    folder->CreateViewObject(window, IID_PPV_ARGS(&menu));
  }
  return menu;
}

std::wstring Take(LPWSTR s) {
  std::wstring out = s ? s : L"";
  ::CoTaskMemFree(s);
  return out;
}

EncodableValue App(const std::wstring& id, const std::wstring& name) {
  return EncodableValue(EncodableMap{
      {EncodableValue("id"), EncodableValue(Utf8FromUtf16(id.c_str()))},
      {EncodableValue("name"), EncodableValue(Utf8FromUtf16(name.c_str()))}});
}

std::wstring Extension(const std::wstring& path) {
  return std::wstring(::PathFindExtensionW(path.c_str()));
}

// Calls |f| with each app Windows knows for this kind of file, until it returns true.
template <typename F>
void EachHandler(const std::wstring& path, F f) {
  std::wstring ext = Extension(path);
  if (ext.empty()) ext = L".txt";
  ComPtr<IEnumAssocHandlers> all;
  if (FAILED(::SHAssocEnumHandlers(ext.c_str(), ASSOC_FILTER_NONE, &all))) {
    return;
  }
  ComPtr<IAssocHandler> one;
  ULONG got = 0;
  while (all->Next(1, one.ReleaseAndGetAddressOf(), &got) == S_OK && got == 1) {
    LPWSTR id = nullptr;
    LPWSTR name = nullptr;
    one->GetName(&id);
    one->GetUIName(&name);
    if (f(one.Get(), Take(id), Take(name))) return;
  }
}

EncodableValue DefaultApp(const std::wstring& path) {
  EncodableList out;
  const std::wstring ext = Extension(path);
  wchar_t name[512];
  DWORD size = ARRAYSIZE(name);
  if (!ext.empty() &&
      SUCCEEDED(::AssocQueryStringW(ASSOCF_INIT_IGNOREUNKNOWN,
                                    ASSOCSTR_FRIENDLYAPPNAME, ext.c_str(),
                                    nullptr, name, &size))) {
    out.push_back(App(L"default", name));
  }
  return EncodableValue(out);
}

// Opens |path| as a double-click in Explorer does, in its own folder; |admin| asks for an
// administrator. False when there's no app for it.
bool Open(HWND window, const std::wstring& path, bool admin) {
  std::wstring dir = path;
  const size_t cut = dir.find_last_of(L"\\/");
  dir = cut == std::wstring::npos ? L"" : dir.substr(0, cut + 1);
  SHELLEXECUTEINFOW info = {};
  info.cbSize = sizeof(info);
  info.fMask = SEE_MASK_FLAG_NO_UI | SEE_MASK_NOASYNC;
  info.hwnd = window;
  info.lpVerb = admin ? L"runas" : nullptr;
  info.lpFile = path.c_str();
  info.lpDirectory = dir.empty() ? nullptr : dir.c_str();
  info.nShow = SW_SHOWNORMAL;
  if (::ShellExecuteExW(&info)) return true;
  // The person said no to Windows' own question: that's an answer too.
  const DWORD error = ::GetLastError();
  return error == ERROR_CANCELLED;
}

// Shows |path| selected in an Explorer window.
bool Reveal(const std::wstring& path) {
  PIDLIST_ABSOLUTE item = nullptr;
  if (FAILED(::SHParseDisplayName(path.c_str(), nullptr, &item, 0, nullptr))) {
    return false;
  }
  const HRESULT shown = ::SHOpenFolderAndSelectItems(item, 0, nullptr, 0);
  ::CoTaskMemFree(item);
  return SUCCEEDED(shown);
}

bool OpenWith(HWND window, const std::wstring& path, const std::wstring& app) {
  if (app == L"default") {
    return Open(window, path, false);
  }
  ComPtr<IShellItem> item;
  ComPtr<IDataObject> data;
  if (FAILED(::SHCreateItemFromParsingName(path.c_str(), nullptr,
                                           IID_PPV_ARGS(&item))) ||
      FAILED(item->BindToHandler(nullptr, BHID_DataObject,
                                 IID_PPV_ARGS(&data)))) {
    return false;
  }
  bool ok = false;
  EachHandler(path, [&](IAssocHandler* handler, const std::wstring& id,
                        const std::wstring&) {
    if (id != app) return false;
    ok = SUCCEEDED(handler->Invoke(data.Get()));
    return true;
  });
  return ok;
}

}  // namespace

ShellIntegration::ShellIntegration(flutter::BinaryMessenger* messenger,
                                   HWND window, HWND view)
    : window_(window), view_(view) {
  // Cut and Copy in Explorer's menu use the OLE clipboard.
  ::OleInitialize(nullptr);
  channel_ = std::make_unique<flutter::MethodChannel<EncodableValue>>(
      messenger, "fluidtransfer/shell",
      &flutter::StandardMethodCodec::GetInstance());
  channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<EncodableValue>& call, Result result) {
        OnCall(call, std::move(result));
      });
}

ShellIntegration::~ShellIntegration() {
  channel_->SetMethodCallHandler(nullptr);
  ::OleUninitialize();
}

void ShellIntegration::InBackground(Result result, std::function<EncodableValue()> work) {
  auto* done = new Done{std::move(result), EncodableValue()};
  std::thread([window = window_, done, work = std::move(work)]() {
    done->value = work();
    // The window is gone when the app closes meanwhile.
    if (!::PostMessageW(window, kDone, 0, reinterpret_cast<LPARAM>(done))) delete done;
  }).detach();
}

void ShellIntegration::OnCall(const flutter::MethodCall<EncodableValue>& call,
                              Result result) {
  static const EncodableMap kNone;
  const EncodableMap* given =
      call.arguments() ? std::get_if<EncodableMap>(call.arguments()) : nullptr;
  const EncodableMap& args = given ? *given : kNone;
  const std::string& method = call.method_name();

  if (method == "contextMenu") {
    if (pending_) {
      result->Success(EncodableValue(""));
      return;
    }
    pending_ = std::make_unique<MenuRequest>();
    pending_->paths = Texts(args, "paths");
    pending_->dir = Text(args, "dir");
    pending_->x = Number(args, "x");
    pending_->y = Number(args, "y");
    pending_->extended = Flag(args, "extended");
    pending_->result = std::move(result);
    ::PostMessageW(window_, kShowMenu, 0, 0);
  } else if (method == "properties") {
    result->Success(EncodableValue(ShowProperties(Texts(args, "paths"))));
  } else if (method == "defaultApp") {
    result->Success(DefaultApp(Text(args, "path")));
  } else if (method == "apps") {
    EncodableList out;
    EachHandler(Text(args, "path"),
                [&](IAssocHandler*, const std::wstring& id,
                    const std::wstring& name) {
                  if (!id.empty() && !name.empty()) out.push_back(App(id, name));
                  return out.size() >= 60;
                });
    result->Success(EncodableValue(out));
  } else if (method == "open") {
    result->Success(
        EncodableValue(Open(window_, Text(args, "path"), Flag(args, "admin"))));
  } else if (method == "reveal") {
    result->Success(EncodableValue(Reveal(Text(args, "path"))));
  } else if (method == "openWith") {
    result->Success(
        EncodableValue(OpenWith(window_, Text(args, "path"), Text(args, "app"))));
  } else if (method == "pdfPages") {
    InBackground(std::move(result), [path = Text(args, "path")]() {
      return EncodableValue(PdfPageCount(path));
    });
  } else if (method == "pdfPage") {
    InBackground(std::move(result), [path = Text(args, "path"), page = Number(args, "page"),
                                     width = Number(args, "width")]() {
      std::vector<uint8_t> png = PdfPage(path, page, width);
      return png.empty() ? EncodableValue() : EncodableValue(std::move(png));
    });
  } else if (method == "chooser") {
    const std::wstring path = Text(args, "path");
    const OPENASINFO info = {path.c_str(), nullptr,
                             OAIF_ALLOW_REGISTRATION | OAIF_EXEC};
    result->Success(
        EncodableValue(SUCCEEDED(::SHOpenWithDialog(window_, &info))));
  } else {
    result->NotImplemented();
  }
}

bool ShellIntegration::ShowProperties(const std::vector<std::wstring>& paths) {
  if (paths.empty()) return false;
  if (paths.size() > 1) {
    ComPtr<IShellItemArray> items = ItemsFor(paths);
    ComPtr<IDataObject> data;
    return items &&
           SUCCEEDED(items->BindToHandler(nullptr, BHID_DataObject,
                                          IID_PPV_ARGS(&data))) &&
           SUCCEEDED(::SHMultiFileProperties(data.Get(), 0));
  }
  SHELLEXECUTEINFOW info = {};
  info.cbSize = sizeof(info);
  info.fMask = SEE_MASK_INVOKEIDLIST;
  info.hwnd = window_;
  info.lpVerb = L"properties";
  info.lpFile = paths.front().c_str();
  info.nShow = SW_SHOW;
  return ::ShellExecuteExW(&info) != FALSE;
}

std::optional<std::string> ShellIntegration::ShowMenu(
    const MenuRequest& request) {
  ComPtr<IContextMenu> menu;
  if (request.paths.empty()) {
    menu = BackgroundMenu(window_, request.dir);
  } else if (ComPtr<IShellItemArray> items = ItemsFor(request.paths)) {
    items->BindToHandler(nullptr, BHID_SFUIObject, IID_PPV_ARGS(&menu));
  }
  if (!menu) return std::nullopt;

  const HMENU popup = ::CreatePopupMenu();
  if (!popup) return std::nullopt;
  UINT flags = CMF_NORMAL;
  if (!request.paths.empty()) flags |= CMF_ITEMMENU | CMF_CANRENAME;
  if (request.extended) flags |= CMF_EXTENDEDVERBS;
  if (FAILED(menu->QueryContextMenu(popup, 0, kFirstCommand, kLastCommand,
                                    flags))) {
    ::DestroyMenu(popup);
    return std::nullopt;
  }
  menu.As(&menu2_);
  menu.As(&menu3_);

  POINT at = {request.x, request.y};
  ::ClientToScreen(view_, &at);
  ::SetForegroundWindow(window_);
  const UINT picked = static_cast<UINT>(
      ::TrackPopupMenuEx(popup, TPM_RETURNCMD | TPM_RIGHTBUTTON, at.x, at.y,
                         window_, nullptr));
  menu2_.Reset();
  menu3_.Reset();

  std::string verb;
  if (picked >= kFirstCommand) {
    const UINT command = picked - kFirstCommand;
    wchar_t name[128] = {};
    menu->GetCommandString(command, GCS_VERBW, nullptr,
                           reinterpret_cast<LPSTR>(name), ARRAYSIZE(name) - 1);
    if (::_wcsicmp(name, L"rename") == 0) {
      verb = "rename";  // Explorer renames in its own list; the app does it in ours.
    } else {
      CMINVOKECOMMANDINFOEX invoke = {};
      invoke.cbSize = sizeof(invoke);
      invoke.fMask = CMIC_MASK_UNICODE | CMIC_MASK_PTINVOKE;
      invoke.hwnd = window_;
      invoke.lpVerb = MAKEINTRESOURCEA(command);
      invoke.lpVerbW = MAKEINTRESOURCEW(command);
      invoke.nShow = SW_SHOWNORMAL;
      invoke.ptInvoke = at;
      menu->InvokeCommand(reinterpret_cast<LPCMINVOKECOMMANDINFO>(&invoke));
    }
  }
  ::DestroyMenu(popup);
  return verb;
}

std::optional<LRESULT> ShellIntegration::HandleMessage(UINT message,
                                                       WPARAM wparam,
                                                       LPARAM lparam) {
  if (message == kDone) {
    const std::unique_ptr<Done> done(reinterpret_cast<Done*>(lparam));
    done->result->Success(done->value);
    return 0;
  }
  if (message == kShowMenu && pending_) {
    // Kept in |pending_| while the menu is open, so a second one can't start.
    const std::optional<std::string> verb = ShowMenu(*pending_);
    Result result = std::move(pending_->result);
    pending_.reset();
    if (verb) {
      result->Success(EncodableValue(*verb));
    } else {
      result->Error("no-menu", "Explorer has no menu for this.");
    }
    return 0;
  }
  switch (message) {
    case WM_DEVICECHANGE:
      // A drive came or went; the app looks which.
      if (wparam == DBT_DEVICEARRIVAL || wparam == DBT_DEVICEREMOVECOMPLETE) {
        channel_->InvokeMethod("devicesChanged", nullptr);
      }
      break;
    case WM_INITMENUPOPUP:
    case WM_DRAWITEM:
    case WM_MEASUREITEM:
    case WM_MENUCHAR: {
      LRESULT out = 0;
      if (menu3_ &&
          SUCCEEDED(menu3_->HandleMenuMsg2(message, wparam, lparam, &out))) {
        return out;
      }
      if (menu2_ && message != WM_MENUCHAR &&
          SUCCEEDED(menu2_->HandleMenuMsg(message, wparam, lparam))) {
        return message == WM_INITMENUPOPUP ? 0 : TRUE;
      }
      break;
    }
  }
  return std::nullopt;
}
