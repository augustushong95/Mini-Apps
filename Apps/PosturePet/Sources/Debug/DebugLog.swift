#if DEBUG
import Foundation

/// Writes a line to stderr, unbuffered. `print` to stdout is fully buffered
/// when the app runs under a pipe, and the output dies with the process when
/// it's killed in a test run; stderr writes land immediately.
enum DebugLog {
    static func log(_ message: String) {
        FileHandle.standardError.write(Data((message + "\n").utf8))
    }
}
#endif
