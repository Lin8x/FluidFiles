#ifndef RUNNER_FILE_CLIPBOARD_H_
#define RUNNER_FILE_CLIPBOARD_H_

#include <flutter_linux/flutter_linux.h>

// Puts files on the system's clipboard and reads the ones other apps put there, over the
// "fluidtransfer/clipboard" channel. Speaks the formats of Dolphin and of GNOME's Files.
void file_clipboard_init(FlView* view);

#endif  // RUNNER_FILE_CLIPBOARD_H_
