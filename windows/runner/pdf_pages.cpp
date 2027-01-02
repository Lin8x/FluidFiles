// C++/WinRT still looks for these in C++17.
#define _SILENCE_EXPERIMENTAL_COROUTINE_DEPRECATION_WARNINGS

#include "pdf_pages.h"

#include <winrt/Windows.Data.Pdf.h>
#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.Storage.Streams.h>
#include <winrt/Windows.Storage.h>

#include <algorithm>

namespace {

using winrt::Windows::Data::Pdf::PdfDocument;
using winrt::Windows::Data::Pdf::PdfPageRenderOptions;
using winrt::Windows::Storage::StorageFile;
using winrt::Windows::Storage::Streams::DataReader;
using winrt::Windows::Storage::Streams::InMemoryRandomAccessStream;

PdfDocument Load(std::wstring path) {
  // It only takes backslashes.
  std::replace(path.begin(), path.end(), L'/', L'\\');
  return PdfDocument::LoadFromFileAsync(StorageFile::GetFileFromPathAsync(path).get()).get();
}

}  // namespace

int PdfPageCount(const std::wstring& path) {
  winrt::init_apartment();
  int count = 0;
  try {
    count = static_cast<int>(Load(path).PageCount());
  } catch (const winrt::hresult_error&) {
    // Not a PDF, or it has a password.
  }
  winrt::uninit_apartment();
  return count;
}

std::vector<uint8_t> PdfPage(const std::wstring& path, int page, int width) {
  winrt::init_apartment();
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
  winrt::uninit_apartment();
  return out;
}
