import Foundation

/// Device-test log for Cap 39: Documents/listen_mode.log. It holds file
/// names, so Release builds never write it. Main thread only.
enum ListenLog {
  static func write(_ fields: @autoclosure () -> [String]) {
    #if DEBUG || WAKETOK_PROBE
      let head = [
        formatter.string(from: Date()), "pid=\(ProcessInfo.processInfo.processIdentifier)",
      ]
      let line = (head + fields()).joined(separator: " | ") + "\n"
      try? handle?.write(contentsOf: Data(line.utf8))
    #endif
  }

  #if DEBUG || WAKETOK_PROBE
    private static let formatter: DateFormatter = {
      let formatter = DateFormatter()
      formatter.locale = Locale(identifier: "en_US_POSIX")
      formatter.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
      return formatter
    }()

    private static let handle: FileHandle? = {
      let url = FileManager.default
        .urls(for: .documentDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("listen_mode.log")
      if !FileManager.default.fileExists(atPath: url.path) {
        // Lines are written while the phone is locked.
        FileManager.default.createFile(
          atPath: url.path,
          contents: nil,
          attributes: [
            .protectionKey: FileProtectionType.completeUntilFirstUserAuthentication
          ]
        )
      }
      let handle = try? FileHandle(forWritingTo: url)
      _ = try? handle?.seekToEnd()
      return handle
    }()
  #endif
}
