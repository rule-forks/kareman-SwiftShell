//
// Released under the MIT License (MIT), http://opensource.org/licenses/MIT
//
// Copyright (c) 2015 Kåre Morstøl, NotTooBad Software (nottoobadsoftware.com)
//

public import Foundation

extension FileHandle {
    public func readSome(encoding: String.Encoding) -> String? {
        let data = self.availableData

        guard !data.isEmpty else { return nil }
        guard let result = String(data: data, encoding: encoding) else {
            fatalError("Could not convert binary data to text.")
        }

        return result
    }

    public func read(encoding: String.Encoding) -> String {
        let data = self.readDataToEndOfFile()

        guard let result = String(data: data, encoding: encoding) else {
            fatalError("Could not convert binary data to text.")
        }

        return result
    }
}

extension FileHandle {
    public func write(_ string: String, encoding: String.Encoding = .utf8) {
        #if !(os(macOS) || os(tvOS))
            guard !string.isEmpty else { return }
        #endif
        guard let data = string.data(using: encoding, allowLossyConversion: false) else {
            fatalError("Could not convert text to binary data.")
        }
        self.write(data)
    }
}

public protocol ReadableStream: AnyObject, TextOutputStreamable, CommandRunning {
    var encoding: String.Encoding { get set }
    var filehandle: FileHandle { get }

    func readSome() -> String?

    func read() -> String
}

extension ReadableStream {
    public func readSome() -> String? {
        filehandle.readSome(encoding: encoding)
    }

    public func read() -> String {
        filehandle.read(encoding: encoding)
    }

    public func lines() -> LazySequence<AnySequence<String>> {
        AnySequence(PartialSourceLazySplitSequence({ self.readSome() }, separator: "\n").map(String.init)).lazy
    }

    public func write<Target: TextOutputStream>(to target: inout Target) {
        while let text = self.readSome() { target.write(text) }
    }

    public var context: any Context {
        var context = CustomContext(main)
        context.stdin = self
        return context
    }

    public func readSomeData() -> Data? {
        let data = filehandle.availableData
        return !data.isEmpty ? data : nil
    }

    @discardableResult public func readData() -> Data {
        filehandle.readDataToEndOfFile()
    }
}

extension ReadableStream {
    public func onOutput(_ handler: @escaping (any ReadableStream) -> Void) {
        let output = Output(stream: self, handler: handler)
        filehandle.readabilityHandler = { _ in
            output.deliver()
        }
    }

    public func onStringOutput(_ handler: @escaping (String) -> Void) {
        self.onOutput { stream in
            if let output = stream.readSome() {
                handler(output)
            }
        }
    }
}

@safe private struct Output: @unchecked Sendable {
    weak var stream: (any ReadableStream)?
    let handler: (any ReadableStream) -> Void
}

public protocol WritableStream: AnyObject, TextOutputStream {
    var encoding: String.Encoding { get set }
    var filehandle: FileHandle { get }

    func write(_ x: String)

    func close()
}

extension WritableStream {
    public func write(_ x: String) {
        filehandle.write(x, encoding: encoding)
    }

    public func close() {
        filehandle.closeFile()
    }

    @warn_unqualified_access
    public func print(_ items: Any..., separator: String = " ", terminator: String = "\n") {
        var iterator = items.lazy.map(String.init(describing:)).makeIterator()
        iterator.next().map(write)
        while let item = iterator.next() {
            write(separator)
            write(item)
        }
        write(terminator)
    }

    public func write(data: Data) {
        filehandle.write(data)
    }
}

public class StdoutStream: WritableStream {
    public var encoding: String.Encoding = .utf8
    public let filehandle = FileHandle.standardOutput

    private init() {}
}

public class FileHandleStream: ReadableStream, WritableStream {
    public let filehandle: FileHandle
    public var encoding: String.Encoding

    public init(_ filehandle: FileHandle, encoding: String.Encoding) {
        self.filehandle = filehandle
        self.encoding = encoding
    }
}

public func streams() -> (any WritableStream, any ReadableStream) {
    let pipe = Pipe()
    return (FileHandleStream(pipe.fileHandleForWriting, encoding: .utf8), FileHandleStream(pipe.fileHandleForReading, encoding: .utf8))
}

extension Output {

    func deliver() {
        stream.map { handler($0) }
    }
}

extension StdoutStream {

    public static var `default`: StdoutStream { StdoutStream() }

    public func write(_ x: String) {
        Swift.print(x, terminator: "")
    }

    public func close() {}
}
