#ifndef RUNNER_PDF_PAGES_H_
#define RUNNER_PDF_PAGES_H_

#include <cstdint>
#include <string>
#include <vector>

// Windows' own PDF reader. Both wait for it, so call them from a thread of their own.

// How many pages a PDF has, or 0 when it can't be read.
int PdfPageCount(const std::wstring& path);

// One page as a PNG that's |width| pixels wide. Empty when it can't be drawn.
std::vector<uint8_t> PdfPage(const std::wstring& path, int page, int width);

#endif  // RUNNER_PDF_PAGES_H_
