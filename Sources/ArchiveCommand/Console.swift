import Foundation
import Synchronization

/// Results go to standard output; progress and notes go to standard error, so output can be piped.
struct Console: Sendable {
    let print: @Sendable (String) -> Void
    /// Replaces the progress line, or clears it when nil.
    let status: @Sendable (String?) -> Void

    static let standard: Console = {
        let last = Mutex<String?>(nil)
        return Console(
            print: { Swift.print($0); fflush(stdout) },
            status: { text in
                guard isatty(STDERR_FILENO) == 1 else { return }
                last.withLock { last in
                    guard text != last else { return }
                    last = text
                    let line = text.map { String($0.prefix((width(of: STDERR_FILENO) ?? 80) - 1)) } ?? ""
                    write("\r\u{1B}[2K" + line)
                }
            })
    }()

    func note(_ text: String) { Self.write(text + "\n") }

    /// Columns to fit a table in, or nil when the output is not a terminal.
    static var width: Int? { width(of: STDOUT_FILENO) }

    private static func width(of file: Int32) -> Int? {
        var size = winsize()
        guard isatty(file) == 1, ioctl(file, TIOCGWINSZ, &size) == 0, size.ws_col > 0 else { return nil }
        return Int(size.ws_col)
    }

    private static func write(_ text: String) { FileHandle.standardError.write(Data(text.utf8)) }
}

extension String {
    /// Titles come from conversations, so they must not be able to control the terminal.
    var plain: String {
        String(String.UnicodeScalarView(unicodeScalars.filter { !$0.properties.isBidiControl }
            .map { $0.properties.generalCategory == .control ? " " : $0 }))
    }
}
