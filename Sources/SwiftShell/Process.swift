public import Foundation

extension Foundation.Process {
    public func launchThrowably() throws {
        #if !os(macOS)
            if let url = self.executableURL, !Files.isExecutableFile(atPath: url.path) {
                throw CommandError.inAccessibleExecutable(path: url.lastPathComponent)
            }
        #endif
        do {
            try run()
        } catch CocoaError.fileNoSuchFile {
            throw CommandError.inAccessibleExecutable(path: self.executableURL?.lastPathComponent ?? "")
        }
    }

    public func finish() throws {
        func commandAsString() -> String {
            let path = self.executableURL?.path ?? ""
            return (self.arguments ?? []).reduce(path) { (acc: String, arg: String) in
                acc + " " + (arg.contains(" ") ? ("\"" + arg + "\"") : arg)
            }
        }
        self.waitUntilExit()
        guard self.terminationStatus == 0 else {
            throw CommandError.returnedErrorCode(command: commandAsString(), errorcode: Int(self.terminationStatus))
        }
    }
}
