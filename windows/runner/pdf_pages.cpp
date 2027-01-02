// C++/WinRT still looks for these in C++17.
#define _SILENCE_EXPERIMENTAL_COROUTINE_DEPRECATION_WARNINGS

#include "pdf_pages.h"

#include <windows.h>

#include <shcore.h>

#include <winrt/Windows.Data.Pdf.h>
#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.Storage.Streams.h>
#include <winrt/Windows.Storage.h>

#include <algorithm>

namespace {

using winrt::Windows::Data::Pdf::PdfDocument;
using winrt::Windows::Data::Pdf::PdfPageRenderOptions;
using winrt::Windows::Storage::FileAccessMode;
using winrt::Windows::Storage::Streams::DataReader;
using winrt::Windows::Storage::Streams::InMemoryRandomAccessStream;
using winrt::Windows::Storage::Streams::IRandomAccessStream;

// Keeps WinRT up for as long as the app runs. Taking it down between two calls leaves the
// objects it remembers pointing nowhere.
void Ready() {
  static const bool ready = [] {
    CO_MTA_USAGE_COOKIE cookie;
    return SUCCEEDED(::CoIncrementMTAUsage(&cookie));
  }();
  (void)ready;
}

PdfDocument Load(std::wstring path) {
  std::replace(path.begin(), path.end(), L'/', L'\\');
  // Opened by its path, as StorageFile asks another process for it, which takes seconds.
  winrt::com_ptr<::IUnknown> raw;
  winrt::check_hresult(::CreateRandomAccessStreamOnFile(
      path.c_str(), static_cast<DWORD>(FileAccessMode::Read), __uuidof(::IUnknown),
      raw.put_void()));
  return PdfDocument::LoadFromStreamAsync(raw.as<IRandomAccessStream>()).get();
}

}  // namespace

int PdfPageCount(const std::wstring& path) {
  Ready();
  int count = 0;
  try {
    count = static_cast<int>(Load(path).PageCount());
  } catch (const winrt::hresult_error&) {
    // Not a PDF, or it has a password.
  }
  return count;
}

std::vector<uint8_t> PdfPage(const std::wstring& path, int page, int width) {
  Ready();
  std::vector<uint8_t> out;
  try {
    const PdfDocument pdf = Load(path);
    if (page >= 0 && static_cast<uint32_t>(page) < pdf.PageCount()) {
      InMemoryRandomAccessStream stream;
      PdfPageRenderOptions options;
      options.DestinationWidth(static_cast<uint32_t>(width));
      pdf.GetPage(static_cast<uint32_t>(page)).RenderToStreamAsync(stream, options).get();
      const uint32_t size = static_cast<uint32_t>(stream.Size());
      DataReader reader(stream.GetInputStreamAt(0));
      reader.LoadAsync(size).get();
      out.resize(size);
      reader.ReadBytes(out);
    }
  } catch (const winrt::hresult_error&) {
    out.clear();
  }
  return out;
}
