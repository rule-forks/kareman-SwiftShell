//
// Released under the MIT License (MIT), http://opensource.org/licenses/MIT
//
// Copyright (c) 2015 Kåre Morstøl, NotTooBad Software (nottoobadsoftware.com)
//

public import Foundation

#if canImport(Darwin)
    // SAFETY: allocated once and never replaced; Foundation documents the shared file manager as safe to call from any thread.
    @safe nonisolated(unsafe) public let Files = FileManager.default
#else
    public let Files = FileManager.default
#endif

public func + (leftpath: URL, rightpath: String) -> URL {
    leftpath.appendingPathComponent(rightpath)
}

public enum FileError: Error {
    case notFound(path: String)
}

extension FileError: CustomStringConvertible {
    public var description: String {
        switch self {
        case .notFound(let path):
            return "Error: '\(path)' does not exist."
        }
    }
}

public func open(_ path: String, encoding: String.Encoding = main.encoding) throws -> any ReadableStream {
    let fixedpath = path.hasPrefix("~") ? NSString(string: path).expandingTildeInPath : path
    return try open(URL(fileURLWithPath: fixedpath, isDirectory: false), encoding: encoding)
}

public func open(_ path: URL, encoding: String.Encoding = main.encoding) throws -> any ReadableStream {
    do {
        return FileHandleStream(try FileHandle(forReadingFrom: path), encoding: encoding)
    } catch {
        try FileError.checkFile(path.path)
        throw error
    }
}

public func open(forWriting path: URL, overwrite: Bool = false, encoding: String.Encoding = main.encoding) throws -> FileHandleStream {
    if overwrite || !Files.fileExists(atPath: path.path) {
        try Files.createDirectory(at: path.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: nil)
        _ = Files.createFile(atPath: path.path, contents: nil, attributes: nil)
    }

    do {
        let filehandle = try FileHandle(forWritingTo: path)
        _ = filehandle.seekToEndOfFile()
        return FileHandleStream(filehandle, encoding: encoding)
    } catch {
        try FileError.checkFile(path.path)
        throw error
    }
}

public func open(forWriting path: String, overwrite: Bool = false, encoding: String.Encoding = main.encoding) throws -> FileHandleStream {
    let fixedpath = path.hasPrefix("~") ? NSString(string: path).expandingTildeInPath : path
    return try open(forWriting: URL(fileURLWithPath: fixedpath, isDirectory: false), overwrite: overwrite, encoding: encoding)
}

extension FileError {

    public static func checkFile(_ path: String) throws {
        if !Files.fileExists(atPath: path) {
            throw notFound(path: path)
        }
    }
}
