//
// Released under the MIT License (MIT), http://opensource.org/licenses/MIT
//
// Copyright (c) 2015 Kåre Morstøl, NotTooBad Software (nottoobadsoftware.com)
//

import Dispatch
public import Foundation
internal import Path

public func exit<T>(errormessage: T, errorcode: Int = 1, file: String = #filePath, line: Int = #line) -> Never {
    #if DEBUG
        main.stderror.print(file + ":\(line):", errormessage)
    #else
        main.stderror.print(errormessage)
    #endif
    exit(Int32(errorcode))
}

public func exit(_ error: any Swift.Error, file: String = #filePath, line: Int = #line) -> Never {
    if let commanderror = error as? CommandError {
        exit(errormessage: commanderror, errorcode: commanderror.errorcode, file: file, line: line)
    } else {
        exit(errormessage: error.localizedDescription, errorcode: error._code, file: file, line: line)
    }
}

public protocol CommandRunning {
    var context: any Context { get }
}

extension CommandRunning where Self: Context {
    public var context: any Context { self }
}

extension CommandRunning {
    func createProcess(_ executable: String, args: [String]) -> Launch {
        func path(for executable: String) -> String {
            guard !executable.contains("/") else {
                return executable
            }
            let path = self.run("/usr/bin/which", executable).stdout
            return path.isEmpty ? executable : path
        }

        let directory: Path::Path?
        do throws(Path::Path.Error) {
            directory = try Path::Path(validating: URL(fileURLWithPath: context.currentdirectory, isDirectory: true).path)
        } catch {
            directory = nil
        }

        return Launch(
            executable: URL(fileURLWithPath: path(for: executable)).path,
            arguments: args,
            environment: context.env,
            directory: directory,
            standardInput: context.stdin.filehandle,
            standardOutput: context.stdout.filehandle,
            standardError: context.stderror.filehandle
        )
    }
}

public enum CommandError: Swift.Error, Equatable {
    case returnedErrorCode(command: String, errorcode: Int)

    case inAccessibleExecutable(path: String)
}

extension CommandError: CustomStringConvertible {
    public var description: String {
        switch self {
        case .inAccessibleExecutable(let path):
            return "Could not execute file at path '\(path)'."

        case .returnedErrorCode(let command, let code):
            return "Command '\(command)' returned with error code \(code)."
        }
    }
}

@safe private final class Drain: @unchecked Sendable {
    private let stream: any ReadableStream
    private(set) var data = Data()

    init(_ stream: any ReadableStream) {
        self.stream = stream
    }
}

public final class RunOutput {
    private let output: AsyncCommand
    private let rawStdout: Data
    private let rawStderror: Data

    public let error: CommandError?

    init(launch command: AsyncCommand) {
        var error: CommandError?
        var stdout = Data()
        let group = DispatchGroup()
        let errors = Drain(command.stderror)

        do {
            try command.process.launchThrowably()

            if command.stdout.filehandle.fileDescriptor != command.stderror.filehandle.fileDescriptor {
                DispatchQueue.global().async(group: group) {
                    errors.read()
                }
            }

            stdout = command.stdout.readData()
            try command.finish()
        } catch let commandError as CommandError {
            error = commandError
        } catch {
            assertionFailure("Unexpected error: \(error)")
        }

        group.wait()

        self.rawStdout = stdout
        self.rawStderror = errors.data
        self.output = command
        self.error = error
    }

    public private(set) lazy var stdout: String = {
        guard let result = String(data: rawStdout, encoding: output.stdout.encoding) else {
            fatalError("Could not convert binary output of stdout to text using encoding \(output.stdout.encoding).")
        }
        return RunOutput.cleanUpOutput(result)
    }()

    public private(set) lazy var stderror: String = {
        guard let result = String(data: rawStderror, encoding: output.stderror.encoding) else {
            fatalError("Could not convert binary output of stderror to text using encoding \(output.stderror.encoding).")
        }
        return RunOutput.cleanUpOutput(result)
    }()
}

extension CommandRunning {
    @available(*, unavailable, message: "Use `run(...).stdout` instead.")
    @discardableResult public func run(_ executable: String, _ args: Any..., combineOutput: Bool = false) -> String {
        fatalError()
    }

    @discardableResult public func run(_ executable: String, _ args: Any..., combineOutput: Bool = false) -> RunOutput {
        let stringargs = args.flatten().map(String.init(describing:))
        let asyncCommand = AsyncCommand(unlaunched: createProcess(executable, args: stringargs), combineOutput: combineOutput)
        return RunOutput(launch: asyncCommand)
    }
}

@safe private struct Completion: @unchecked Sendable {
    let call: () -> Void
}

public class PrintedAsyncCommand {
    fileprivate let process: Launch

    init(unlaunched process: Launch, combineOutput: Bool) {
        self.process = process

        if combineOutput {
            process.standardError = process.standardOutput
        }
    }

    convenience init(launch process: Launch, failure: (any Swift.Error) -> Never) {
        self.init(unlaunched: process, combineOutput: false)
        do {
            try process.launchThrowably()
        } catch {
            failure(error)
        }
    }

    public var isRunning: Bool { process.isRunning }

    public func stop() {
        process.terminate()
    }

    public func interrupt() {
        process.interrupt()
    }

    @discardableResult public func suspend() -> Bool {
        process.suspend()
    }

    @discardableResult public func resume() -> Bool {
        process.resume()
    }

    @discardableResult public func finish() throws -> Self {
        try process.finish()
        return self
    }

    public func exitcode() -> Int {
        process.waitUntilExit()
        return Int(process.terminationStatus)
    }

    public func terminationReason() -> Foundation.Process.TerminationReason {
        process.waitUntilExit()
        return process.terminationReason
    }

    @discardableResult public func onCompletion(_ handler: @escaping (PrintedAsyncCommand) -> Void) -> Self {
        let completion = Completion { handler(self) }
        process.whenEnded { completion.call() }
        return self
    }
}

public final class AsyncCommand: PrintedAsyncCommand {
    public let stdout: any ReadableStream
    public let stderror: any ReadableStream

    override init(unlaunched process: Launch, combineOutput: Bool) {
        let outpipe = Pipe()
        process.standardOutput = outpipe.fileHandleForWriting
        process.handedOver = [outpipe.fileHandleForWriting]
        stdout = FileHandleStream(outpipe.fileHandleForReading, encoding: main.encoding)

        if combineOutput {
            stderror = stdout
        } else {
            let errorpipe = Pipe()
            process.standardError = errorpipe.fileHandleForWriting
            process.handedOver.append(errorpipe.fileHandleForWriting)
            stderror = FileHandleStream(errorpipe.fileHandleForReading, encoding: main.encoding)
        }

        super.init(unlaunched: process, combineOutput: combineOutput)
    }

    @discardableResult override public func onCompletion(_ handler: @escaping (AsyncCommand) -> Void) -> Self {
        let completion = Completion { handler(self) }
        process.whenEnded { completion.call() }
        return self
    }
}

extension CommandRunning {
    public func runAsync(_ executable: String, _ args: Any..., file: String = #filePath, line: Int = #line) -> AsyncCommand {
        let stringargs = args.flatten().map(String.init(describing:))
        return AsyncCommand(launch: createProcess(executable, args: stringargs)) { exit(errormessage: $0, file: file, line: line) }
    }

    public func runAsyncAndPrint(_ executable: String, _ args: Any..., file: String = #filePath, line: Int = #line) -> PrintedAsyncCommand {
        let stringargs = args.flatten().map(String.init(describing:))
        return PrintedAsyncCommand(launch: createProcess(executable, args: stringargs)) { exit(errormessage: $0, file: file, line: line) }
    }
}

extension CommandRunning {
    public func runAndPrint(_ executable: String, _ args: Any...) throws {
        let stringargs = args.flatten().map(String.init(describing:))
        let process = createProcess(executable, args: stringargs)

        try process.launchThrowably()
        try process.finish()
    }
}

@discardableResult public func run(_ executable: String, _ args: Any..., combineOutput: Bool = false) -> RunOutput {
    main.run(executable, args, combineOutput: combineOutput)
}

@available(*, unavailable, message: "Use `run(...).stdout` instead.")
@discardableResult public func run(_ executable: String, _ args: Any..., combineOutput: Bool = false) -> String {
    fatalError()
}

public func runAsync(_ executable: String, _ args: Any..., file: String = #filePath, line: Int = #line) -> AsyncCommand {
    main.runAsync(executable, args, file: file, line: line)
}

public func runAsyncAndPrint(_ executable: String, _ args: Any..., file: String = #filePath, line: Int = #line) -> PrintedAsyncCommand {
    main.runAsyncAndPrint(executable, args, file: file, line: line)
}

public func runAndPrint(_ executable: String, _ args: Any...) throws {
    try main.runAndPrint(executable, args)
}

extension CommandError {

    public var errorcode: Int {
        switch self {
        case .returnedErrorCode(_, let code):
            return code

        case .inAccessibleExecutable:
            return 127
        }
    }
}

extension Drain {

    func read() {
        data = stream.readData()
    }
}

extension RunOutput {

    private static func cleanUpOutput(_ text: String) -> String {
        let afterfirstnewline = text.firstIndex(of: "\n").map(text.index(after:))
        return (afterfirstnewline == nil || afterfirstnewline == text.endIndex)
            ? text.trimmingCharacters(in: .whitespacesAndNewlines)
            : text
    }

    public var exitcode: Int { output.exitcode() }

    public var succeeded: Bool { exitcode == 0 }

    @discardableResult
    public static func && (lhs: RunOutput, rhs: @autoclosure () -> RunOutput) -> RunOutput {
        guard lhs.succeeded else { return lhs }
        return rhs()
    }

    @discardableResult
    public static func || (lhs: RunOutput, rhs: @autoclosure () -> RunOutput) -> RunOutput {
        if lhs.succeeded { return lhs }
        return rhs()
    }
}
