import Foundation
@_spi(Syscall) internal import Kernel
internal import Path
internal import Process

@safe final class Launch: @unchecked Sendable {
    let executable: String
    let arguments: [String]
    let environment: [String: String]
    let directory: Path::Path?
    var standardInput: FileHandle
    var standardOutput: FileHandle
    var standardError: FileHandle
    var handedOver: [FileHandle] = []

    private let state = NSCondition()
    private var id: Kernel.Process.ID?
    private var ended: (status: Int32, signaled: Bool)?
    private var suspensions = 0
    private var handler: (@Sendable () -> Void)?

    init(
        executable: String,
        arguments: [String],
        environment: [String: String],
        directory: Path::Path?,
        standardInput: FileHandle,
        standardOutput: FileHandle,
        standardError: FileHandle
    ) {
        self.executable = executable
        self.arguments = arguments
        self.environment = environment
        self.directory = directory
        self.standardInput = standardInput
        self.standardOutput = standardOutput
        self.standardError = standardError
    }
}

extension Launch {

    func launchThrowably() throws {
        let inaccessible = CommandError.inAccessibleExecutable(path: URL(fileURLWithPath: executable).lastPathComponent)
        guard Files.isExecutableFile(atPath: executable), let directory else { throw inaccessible }
        let child: Kernel.Process.ID
        do {
            let configuration = Process::Process.Spawn.Configuration(
                executable: executable,
                arguments: arguments,
                environment: environment,
                stdin: Self.stream(standardInput),
                stdout: Self.stream(standardOutput),
                stderr: Self.stream(standardError),
                directory: directory
            )
            child = try Process::Process.Spawn.spawn(configuration).id
        } catch {
            var isDirectory: ObjCBool = false
            guard unsafe Files.fileExists(atPath: directory.string, isDirectory: &isDirectory), isDirectory.boolValue else { throw inaccessible }
            throw error
        }
        state.withLock { id = child }
        handedOver.forEach { $0.closeFile() }
        Thread.detachNewThread { self.reap(child) }
    }

    private static func stream(_ handle: FileHandle) -> Process::Process.Stream {
        let number = handle.fileDescriptor
        guard number >= 0 else { return .null }
        let descriptor = Kernel.Descriptor(_rawValue: number)
        let lent = Process::Process.Stream.Descriptor(descriptor)
        _ = descriptor.take()
        return .descriptor(lent)
    }

    private func reap(_ child: Kernel.Process.ID) {
        while true {
            do {
                try Kernel.Process.Wait.exit(of: child)
                break
            } catch {
                guard error.code == .posix(EINTR) else { break }
            }
        }
        let handler: (@Sendable () -> Void)? = state.withLock {
            let status = (try? Kernel.Process.Wait.wait(.process(child)))?.status
            if let status, status.signaled {
                ended = (status.terminating.signal.map { Int32($0) } ?? 0, true)
            } else {
                ended = (status?.exit.code ?? 0, false)
            }
            state.broadcast()
            return self.handler
        }
        handler?()
    }

    var isRunning: Bool {
        state.withLock { id != nil && ended == nil }
    }

    func whenEnded(_ action: @escaping @Sendable () -> Void) {
        let ended: Bool = state.withLock {
            handler = action
            return self.ended != nil
        }
        if ended { Thread.detachNewThread(action) }
    }

    @discardableResult
    private func send(_ signal: Kernel.Signal.Number) -> Bool {
        guard let id, ended == nil else { return false }
        do {
            try Kernel.Process.Kill.kill(id, signal)
            return true
        } catch {
            return false
        }
    }

    func terminate() {
        state.withLock { _ = send(.terminate) }
    }

    func interrupt() {
        state.withLock { _ = send(.interrupt) }
    }

    func suspend() -> Bool {
        state.withLock {
            guard send(.stop) else { return false }
            suspensions += 1
            return true
        }
    }

    func resume() -> Bool {
        state.withLock {
            let resumed = suspensions == 1 ? send(.continue) : true
            if resumed { suspensions -= 1 }
            return resumed
        }
    }

    func waitUntilExit() {
        state.withLock {
            while id != nil, ended == nil { state.wait() }
        }
    }

    var terminationStatus: Int32 {
        state.withLock { ended?.status ?? 127 }
    }

    var terminationReason: Foundation.Process.TerminationReason {
        state.withLock { ended?.signaled == true ? .uncaughtSignal : .exit }
    }

    func finish() throws {
        waitUntilExit()
        let status = terminationStatus
        guard status == 0 else {
            let command = arguments.reduce(executable) { (command: String, argument: String) in
                command + " " + (argument.contains(" ") ? ("\"" + argument + "\"") : argument)
            }
            throw CommandError.returnedErrorCode(command: command, errorcode: Int(status))
        }
    }
}
