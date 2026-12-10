// Y2KFM: a file browser whose windows are drawn by Kaleidoscope schemes.
// This target is the Mac part only; everything it shows comes from FMUI.
#if os(macOS)
import AppKit

let app = NSApplication.shared
let appDelegate = AppDelegate()
app.delegate = appDelegate
app.setActivationPolicy(.regular)
app.run()
#else
print("Y2KFM is a Mac app. On other systems, y2kfm-selftest checks its windows and draws them to PNG files.")
#endif
