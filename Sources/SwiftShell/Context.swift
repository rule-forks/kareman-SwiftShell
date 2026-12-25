//
// Released under the MIT License (MIT), http://opensource.org/licenses/MIT
//
// Copyright (c) 2015 Kåre Morstøl, NotTooBad Software (nottoobadsoftware.com)
//

public import Foundation

public protocol Context: CustomDebugStringConvertible {
    var env: [String: String] { get set }
    var stdin: any ReadableStream { get set }
    var stdout: any WritableStream { get set }
    var stderror: any WritableStream { get set }

    var currentdirectory: String { get set }
}

extension Context {
    public var debugDescription: String {
        var result = ""
        debugPrint("stdin:", stdin, "stdout:", stdout, "stderror:", stderror, "currentdirectory:", currentdirectory, to: &result)
        debugPrint("env:", env, to: &result)
        return result
    }
}

public struct CustomContext: Context, CommandRunning {
    public var env: [String: String]
    public var stdin: any ReadableStream
    public var stdout: any WritableStream
    public var stderror: any WritableStream

    public var currentdirectory: String

    public init() {
        let encoding = String.Encoding.utf8
        env = [String: String]()
        stdin = FileHandleStream(FileHandle.nullDevice, encoding: encoding)
        stdout = FileHandleStream(FileHandle.nullDevice, encoding: encoding)
        stderror = FileHandleStream(FileHandle.nullDevice, encoding: encoding)
        currentdirectory = main.currentdirectory
    }

    public init(_ context: any Context) {
        env = context.env
        stdin = context.stdin
        stdout = context.stdout
        stderror = context.stderror
        currentdirectory = context.currentdirectory
    }
}

private func createTempdirectory() -> String {
    let name = URL(fileURLWithPath: main.path).lastPathComponent
    let tempdirectory = URL(fileURLWithPath: NSTemporaryDirectory()) + (name + "-" + ProcessInfo.processInfo.globallyUniqueString)
    do {
        try Files.createDirectory(atPath: tempdirectory.path, withIntermediateDirectories: true, attributes: nil)
        return tempdirectory.path + "/"
    } catch let error as NSError {
        exit(errormessage: "Could not create new temporary directory '\(tempdirectory)':\n\(error.localizedDescription)", errorcode: error.code)
    } catch {
        exit(errormessage: "Unexpected error: \(error)")
    }
}

extension CommandLine {
    static var safeArguments: [String] {
        self.argc == 0 ? [] : self.arguments
    }
}

@safe public final class MainContext: Context, CommandRunning, @unchecked Sendable {
    public var encoding = String.Encoding.utf8

    public lazy var env = ProcessInfo.processInfo.environment as [String: String]
    public lazy var stdin: any ReadableStream = {
        FileHandleStream(FileHandle.standardInput, encoding: encoding)
    }()

    public lazy var stdout: any WritableStream = {
        let stdout = StdoutStream.default
        stdout.encoding = encoding
        return stdout
    }()

    public lazy var stderror: any WritableStream = {
        FileHandleStream(FileHandle.standardError, encoding: encoding)
    }()

    public private(set) lazy var tempdirectory: String = createTempdirectory()

    public private(set) lazy var arguments: [String] = Array(CommandLine.safeArguments.dropFirst())

    public private(set) lazy var path: String = CommandLine.safeArguments.first ?? ""

    fileprivate init() {}
}

public let main = MainContext()

extension MainContext {

    public var currentdirectory: String {
        get { return Files.currentDirectoryPath + "/" }
        set {
            if !Files.changeCurrentDirectoryPath(newValue) {
                exit(errormessage: "Could not change the working directory to \(newValue)")
            }
        }
    }
}
