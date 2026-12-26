import Foundation
import SwiftShell

/// An open descriptor that is not close-on-exec, at a number no pipe of either side reaches.
let held: Int32 = 200
_ = dup2(2, held)

/// A way SwiftShell runs a command.
enum Way: CaseIterable {
	case run
	case print
	case asynchronously
}

/// One command with its arguments, environment, directory and input, and the one way it is run.
struct Command {
	var executable: String
	var arguments: [String]
	var environment: [String: String]
	var directory: String
	var input: String
	var combined: Bool
	var launches: Bool
	var way: Way

	var text: String {
		"\(executable) \(arguments.map { $0.debugDescription }.joined(separator: " ")) env \(environment.sorted { $0.key < $1.key }) in \(directory) stdin \(input.debugDescription) combined \(combined) way \(way)"
	}

	init(_ random: inout Random) {
		let words = ["one", "two words", "é ü €", "a\"b", "$HOME", "", "-n", "*", "tab\there", "line\nbreak", "x=1"]
		func word() -> String { random.pick(words) }
		directory = random.pick(["/", "/usr", "/tmp"])
		environment = ["PATH": "/usr/bin:/bin", "LANG": "C.UTF-8"]
		for _ in 0..<random.number(0...3) { environment["V" + String(random.number(1...4))] = word() }
		input = random.chance(40) ? "first " + word() + "\nsecond\n" : ""
		combined = random.chance(25)
		launches = true
		way = .run
		arguments = []
		executable = "/bin/bash"
		// On macOS the original ends or hangs on a command that cannot be started, and a hang costs the program's 20 seconds.
		// One input in 200 shows that listed difference often enough and leaves the time to the others.
		let kind = random.number(0...9)
		switch kind == 8 && !random.chance(5) ? 9 : kind {
		case 0:
			executable = random.pick(["echo", "/bin/echo", "printf"])
			arguments = (0..<random.number(1...4)).map { _ in word() }
		case 1:
			arguments = ["-c", "echo \"$V1|$V2|$V3\"; pwd; exit \(random.number(0...255))"]
		case 2:
			arguments = ["-c", "cat; echo err >&2"]
		case 3:
			arguments = ["-c", "kill -\(random.pick(["HUP", "INT", "TERM", "KILL", "PIPE", "USR1", "QUIT"])) $$; echo still here"]
		case 4:
			let size = random.pick([0, 1, 4096, 65535, 65537, 200000])
			arguments = ["-c", "head -c \(size) /dev/zero | tr '\\0' a; head -c \(size) /dev/zero | tr '\\0' b >&2"]
		case 5:
			arguments = ["-c", "env | grep -v '^_=' | sort"]
		case 6:
			arguments = ["-c", "yes | head -n \(random.number(1...3)); echo ${PIPESTATUS[@]}"]
		case 7:
			// One descriptor that this program holds open. The original at times lets one of its own through, which no input decides.
			arguments = ["-c", "(: >&\(held)) 2>/dev/null && echo open; echo end"]
		case 8:
			executable = random.pick(["notachance", "/no/such/file", "/etc/hosts"])
			launches = false
		default:
			executable = "/bin/sh"
			arguments = ["-c", "printf '%s\\n' \"$@\"; test $# -gt 1", "sh"] + (0..<random.number(0...3)).map { _ in word() }
		}
		// One way for each input: all three for each take the original more than half an hour on macOS.
		way = random.pick(Way.allCases)
	}

	/// The same command with each accented letter as a letter and its accent apart, the form Foundation gives a command on macOS.
	/// Both sides agree on it only where the original changes the form and nothing else, and this package changes nothing.
	var decomposed: Command {
		var command = self
		command.arguments = arguments.map(\.decomposedStringWithCanonicalMapping)
		command.environment = environment.mapValues(\.decomposedStringWithCanonicalMapping)
		return command
	}

	var context: CustomContext {
		var context = CustomContext(main)
		context.env = environment
		context.currentdirectory = directory
		if !input.isEmpty {
			let (writer, reader) = streams()
			writer.write(input)
			writer.close()
			context.stdin = reader
		} else {
			context.stdin = CustomContext().stdin
		}
		return context
	}
}

/// On macOS the original hangs on some commands that cannot be started. Five seconds show that as well as the program's 20.
func limit(_ command: Command) {
	if !command.launches { alarm(5) }
}

func shown(_ text: String) -> String {
	text.count > 400 ? "\(text.count) characters \(text.prefix(20).debugDescription)" : text.debugDescription
}

Same(
	make: Command.init,
	show: \.text,
	causes: [
		("a command that cannot be started", { command in
			guard !command.launches else { return command }
			var command = command
			command.executable = "/usr/bin/true"
			command.launches = true
			return command
		}),
		("an accented letter in an argument or a variable", \.decomposed),
	],
	operations: [
		("run", { command in
			guard command.way == .run else { return "not run" }
			limit(command)
			let result = command.context.run(command.executable, command.arguments, combineOutput: command.combined)
			let error = result.error.map(String.init(describing:)) ?? "none"
			guard command.launches else { return "error \(error) succeeded \(result.succeeded)" }
			return "exit \(result.exitcode) error \(error) out \(shown(result.stdout)) err \(shown(result.stderror))"
		}),
		("run and print", { command in
			guard command.way == .print else { return "not run" }
			limit(command)
			var context = command.context
			let (writer, reader) = streams()
			let (errorWriter, errorReader) = streams()
			context.stdout = writer
			context.stderror = errorWriter
			// Read while the command writes, or a large output fills the pipe.
			let group = DispatchGroup()
			nonisolated(unsafe) var out = ""
			nonisolated(unsafe) var errors = ""
			nonisolated(unsafe) let first = reader
			nonisolated(unsafe) let second = errorReader
			DispatchQueue.global().async(group: group) { out = first.read() }
			DispatchQueue.global().async(group: group) { errors = second.read() }
			var thrown = "nothing"
			do { try context.runAndPrint(command.executable, command.arguments) } catch { thrown = String(describing: error) }
			writer.close()
			errorWriter.close()
			group.wait()
			return "threw \(thrown) out \(shown(out)) err \(shown(errors))"
		}),
		("run asynchronously", { command in
			// A command that cannot start ends the program, in both.
			guard command.way == .asynchronously, command.launches, !command.arguments.contains(where: { $0.contains("head -c") }) else { return "not run" }
			let running = command.context.runAsync(command.executable, command.arguments)
			var thrown = "nothing"
			do { try running.finish() } catch { thrown = String(describing: error) }
			let reason = running.terminationReason() == .exit ? "exit" : "signal"
			return "threw \(thrown) reason \(reason) exit \(running.exitcode()) running \(running.isRunning) out \(shown(running.stdout.read())) err \(shown(running.stderror.read()))"
		}),
	]
).run()
