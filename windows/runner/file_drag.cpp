#include "file_drag.h"

#include <flutter/method_result_functions.h>
#include <flutter/standard_method_codec.h>
#include <flutter_windows.h>
#include <shellapi.h>
#include <shlobj.h>
#include <shobjidl.h>
#include <wrl/client.h>

#include <utility>

#include "utils.h"

using flutter::EncodableList;
using flutter::EncodableMap;
using flutter::EncodableValue;
using Microsoft::WRL::ComPtr;

namespace {

// Posted to the window so the drag runs from a clean message loop, not from inside the call
// Dart made.
constexpr UINT kStartDrag = WM_APP + 0x47;

std::wstring Wide(const std::string& s) {
  const int n = ::MultiByteToWideChar(CP_UTF8, 0, s.data(),
                                      static_cast<int>(s.size()), nullptr, 0);
  std::wstring out(static_cast<size_t>(n), L'\0');
  ::MultiByteToWideChar(CP_UTF8, 0, s.data(), static_cast<int>(s.size()),
                        out.data(), n);
  return out;
}

// The same data Explorer drags, so every app that takes files from Explorer takes these.
ComPtr<IDataObject> DataFor(const std::vector<std::wstring>& paths) {
  std::vector<PIDLIST_ABSOLUTE> ids;
  for (const std::wstring& path : paths) {
    PIDLIST_ABSOLUTE id = nullptr;
    if (SUCCEEDED(::SHParseDisplayName(path.c_str(), nullptr, &id, 0, nullptr))) {
      ids.push_back(id);
    }
  }
  ComPtr<IShellItemArray> items;
  ComPtr<IDataObject> data;
  if (!ids.empty() &&
      SUCCEEDED(::SHCreateShellItemArrayFromIDLists(
          static_cast<UINT>(ids.size()),
          const_cast<PCIDLIST_ABSOLUTE_ARRAY>(ids.data()), &items))) {
    items->BindToHandler(nullptr, BHID_DataObject, IID_PPV_ARGS(&data));
  }
  for (PIDLIST_ABSOLUTE id : ids) ::CoTaskMemFree(id);
  return data;
}

bool ButtonHeld() {
  const int button = ::GetSystemMetrics(SM_SWAPBUTTON) ? VK_RBUTTON : VK_LBUTTON;
  return (::GetAsyncKeyState(button) & 0x8000) != 0;
}

}  // namespace

// Files dragged over the window, from here or from another app.
class FileDropTarget : public IDropTarget {
 public:
  FileDropTarget(
      std::shared_ptr<flutter::MethodChannel<EncodableValue>> channel,
      HWND view)
      : channel_(std::move(channel)), view_(view) {}
  virtual ~FileDropTarget() = default;

  // Whether the files being dragged are the app's own.
  void set_own(bool own) { own_ = own; }

  // The channel goes away with the window; OLE may hold on to this a little longer.
  void Close() { channel_.reset(); }

  HRESULT STDMETHODCALLTYPE QueryInterface(REFIID iid, void** out) override {
    if (iid == IID_IUnknown || iid == IID_IDropTarget) {
      AddRef();
      *out = static_cast<IDropTarget*>(this);
      return S_OK;
    }
    *out = nullptr;
    return E_NOINTERFACE;
  }
  ULONG STDMETHODCALLTYPE AddRef() override { return ::InterlockedIncrement(&refs_); }
  ULONG STDMETHODCALLTYPE Release() override {
    const ULONG left = ::InterlockedDecrement(&refs_);
    if (left == 0) delete this;
    return left;
  }

  HRESULT STDMETHODCALLTYPE DragEnter(IDataObject* data, DWORD keys, POINTL at,
                                      DWORD* effect) override {
    FORMATETC format = {CF_HDROP, nullptr, DVASPECT_CONTENT, -1, TYMED_HGLOBAL};
    files_ = data != nullptr && data->QueryGetData(&format) == S_OK;
    answer_ = Answer::kNone;
    return DragOver(keys, at, effect);
  }

  HRESULT STDMETHODCALLTYPE DragOver(DWORD keys, POINTL at,
                                     DWORD* effect) override {
    if (!files_ || !channel_) {
      *effect = DROPEFFECT_NONE;
      return S_OK;
    }
    // Dart answers a moment later. Windows asks again all the time, so the pointer follows.
    ComPtr<FileDropTarget> self(this);
    channel_->InvokeMethod(
        "motion", std::make_unique<EncodableValue>(Describe(keys, at)),
        std::make_unique<flutter::MethodResultFunctions<EncodableValue>>(
            [self](const EncodableValue* value) {
              const std::string* s =
                  value ? std::get_if<std::string>(value) : nullptr;
              self->answer_ = s && *s == "move"   ? Answer::kMove
                              : s && *s == "copy" ? Answer::kCopy
                                                  : Answer::kNone;
            },
            nullptr, nullptr));
    *effect = Effect(*effect);
    return S_OK;
  }

  HRESULT STDMETHODCALLTYPE DragLeave() override {
    if (channel_) channel_->InvokeMethod("leave", nullptr);
    return S_OK;
  }

  HRESULT STDMETHODCALLTYPE Drop(IDataObject* data, DWORD keys, POINTL at,
                                 DWORD* effect) override {
    EncodableList paths;
    FORMATETC format = {CF_HDROP, nullptr, DVASPECT_CONTENT, -1, TYMED_HGLOBAL};
    STGMEDIUM medium = {};
    if (data != nullptr && data->GetData(&format, &medium) == S_OK) {
      const HDROP drop = static_cast<HDROP>(medium.hGlobal);
      const UINT count = ::DragQueryFileW(drop, 0xFFFFFFFF, nullptr, 0);
      for (UINT i = 0; i < count; i++) {
        std::wstring path(::DragQueryFileW(drop, i, nullptr, 0) + 1, L'\0');
        ::DragQueryFileW(drop, i, path.data(), static_cast<UINT>(path.size()));
        paths.push_back(EncodableValue(Utf8FromUtf16(path.c_str())));
      }
      ::ReleaseStgMedium(&medium);
    }
    EncodableMap args = Describe(keys, at);
    args[EncodableValue("paths")] = EncodableValue(paths);
    if (channel_) {
      channel_->InvokeMethod("drop", std::make_unique<EncodableValue>(args));
    }
    *effect = paths.empty() ? DROPEFFECT_NONE : Effect(*effect);
    return S_OK;
  }

 private:
  enum class Answer { kNone, kCopy, kMove };

  // Never "move" to another app: it would delete its files, and FluidFiles copied them.
  DWORD Effect(DWORD allowed) const {
    if (answer_ == Answer::kNone) return DROPEFFECT_NONE;
    if (own_ && answer_ == Answer::kMove) return DROPEFFECT_MOVE;
    if (allowed & DROPEFFECT_COPY) return DROPEFFECT_COPY;
    return allowed & DROPEFFECT_LINK;
  }

  EncodableMap Describe(DWORD keys, POINTL at) const {
    POINT point = {at.x, at.y};
    ::ScreenToClient(view_, &point);
    const double scale = FlutterDesktopGetDpiForHWND(view_) / 96.0;
    return EncodableMap{
        {EncodableValue("x"), EncodableValue(point.x / scale)},
        {EncodableValue("y"), EncodableValue(point.y / scale)},
        {EncodableValue("own"), EncodableValue(own_)},
        {EncodableValue("ctrl"), EncodableValue((keys & MK_CONTROL) != 0)},
        {EncodableValue("shift"), EncodableValue((keys & MK_SHIFT) != 0)}};
  }

  LONG refs_ = 1;
  std::shared_ptr<flutter::MethodChannel<EncodableValue>> channel_;
  HWND view_;
  bool own_ = false;
  bool files_ = false;
  Answer answer_ = Answer::kNone;
};

FileDrag::FileDrag(flutter::BinaryMessenger* messenger, HWND window, HWND view)
    : window_(window), view_(view) {
  ::OleInitialize(nullptr);
  channel_ = std::make_shared<flutter::MethodChannel<EncodableValue>>(
      messenger, "fluidtransfer/drag",
      &flutter::StandardMethodCodec::GetInstance());
  channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<EncodableValue>& call, Result result) {
        if (call.method_name() == "hello") {
          result->Success(EncodableValue(true));
          return;
        }
        if (call.method_name() != "start") {
          result->NotImplemented();
          return;
        }
        std::vector<std::wstring> paths;
        if (const auto* args = std::get_if<EncodableMap>(call.arguments())) {
          const auto it = args->find(EncodableValue("paths"));
          const auto* list = it == args->end()
                                 ? nullptr
                                 : std::get_if<EncodableList>(&it->second);
          if (list) {
            for (const EncodableValue& e : *list) {
              if (const auto* s = std::get_if<std::string>(&e)) {
                paths.push_back(Wide(*s));
              }
            }
          }
        }
        if (paths.empty() || result_) {
          result->Success(EncodableValue(false));
          return;
        }
        paths_ = std::move(paths);
        result_ = std::move(result);
        ::PostMessageW(window_, kStartDrag, 0, 0);
      });
  target_ = new FileDropTarget(channel_, view_);
  ::RegisterDragDrop(view_, target_);
}

FileDrag::~FileDrag() {
  ::RevokeDragDrop(view_);
  target_->Close();
  target_->Release();
  channel_->SetMethodCallHandler(nullptr);
  ::OleUninitialize();
}

bool FileDrag::HandleMessage(UINT message) {
  if (message != kStartDrag) return false;
  if (!result_) return true;
  // |result_| stays set while the drag runs, so a second one can't start.
  const bool ran = Run(paths_);
  Result result = std::move(result_);
  result->Success(EncodableValue(ran));
  return true;
}

bool FileDrag::Run(const std::vector<std::wstring>& paths) {
  // The button may be up again by now: then there's nothing to drag.
  if (!ButtonHeld()) return false;
  const ComPtr<IDataObject> data = DataFor(paths);
  if (!data) return false;
  // Windows keeps the button's release for itself from here on, so Flutter gets its own.
  POINT at = {};
  ::GetCursorPos(&at);
  ::ScreenToClient(view_, &at);
  ::SendMessageW(view_, WM_LBUTTONUP, 0, MAKELPARAM(at.x, at.y));
  target_->set_own(true);
  DWORD effect = DROPEFFECT_NONE;
  // Explorer moves the files itself when they're dropped there, so nothing is deleted here.
  ::SHDoDragDrop(window_, data.Get(), nullptr,
                 DROPEFFECT_COPY | DROPEFFECT_MOVE | DROPEFFECT_LINK, &effect);
  target_->set_own(false);
  return true;
}
