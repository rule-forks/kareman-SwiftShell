//
// Released under the MIT License (MIT), http://opensource.org/licenses/MIT
//
// Copyright (c) 2015 Kåre Morstøl, NotTooBad Software (nottoobadsoftware.com)
//

import Foundation

extension String: CommandRunning {
    public var context: any Context {
        var context = CustomContext(main)
        let (writer, reader) = streams()

        writer.write(self)
        writer.close()
        context.stdin = reader
        return context
    }
}

extension String {
    public func lines() -> [String] {
        split(separator: "\n").map(String.init)
    }
}
