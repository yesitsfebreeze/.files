// Return success for native image formats without opening or reading the clipboard.
#include <windows.h>

void entry(void) {
    BOOL image = IsClipboardFormatAvailable(CF_DIB) ||
                 IsClipboardFormatAvailable(CF_DIBV5) ||
                 IsClipboardFormatAvailable(CF_BITMAP) ||
                 IsClipboardFormatAvailable(RegisterClipboardFormatW(L"PNG"));
    ExitProcess(image ? 0 : 1);
}
