//
// Released under the MIT License (MIT), http://opensource.org/licenses/MIT
//
// Copyright (c) 2015 Kåre Morstøl, NotTooBad Software (nottoobadsoftware.com)
//

import Foundation

extension CommandRunning {
    @available(*, unavailable, message: "Use `run(bash: ...).stdout` instead.")
    @discardableResult public func run(bash bashcommand: String, combineOutput: Bool = false) -> String {
        fatalError()
    }

    @discardableResult public func run(bash bashcommand: String, combineOutput: Bool = false) -> RunOutput {
        run("/bin/bash", "-c", bashcommand, combineOutput: combineOutput)
    }

    public func runAsync(bash bashcommand: String, file: String = #filePath, line: Int = #line) -> AsyncCommand {
        runAsync("/bin/bash", "-c", bashcommand, file: file, line: line)
    }

    public func runAsyncAndPrint(bash bashcommand: String, file: String = #filePath, line: Int = #line) -> PrintedAsyncCommand {
        runAsyncAndPrint("/bin/bash", "-c", bashcommand, file: file, line: line)
    }

    public func runAndPrint(bash bashcommand: String) throws {
        try runAndPrint("/bin/bash", "-c", bashcommand)
    }
}

@available(*, unavailable, message: "Use `run(bash: ...).stdout` instead.")
@discardableResult public func run(bash bashcommand: String, combineOutput: Bool = false) -> String {
    fatalError()
}

@discardableResult public func run(bash bashcommand: String, combineOutput: Bool = false) -> RunOutput {
    main.run(bash: bashcommand, combineOutput: combineOutput)
}

public func runAsync(bash bashcommand: String, file: String = #filePath, line: Int = #line) -> AsyncCommand {
    main.runAsync(bash: bashcommand, file: file, line: line)
}

public func runAsyncAndPrint(bash bashcommand: String, file: String = #filePath, line: Int = #line) -> PrintedAsyncCommand {
    main.runAsyncAndPrint(bash: bashcommand, file: file, line: line)
}

public func runAndPrint(bash bashcommand: String) throws {
    try main.runAndPrint(bash: bashcommand)
}
