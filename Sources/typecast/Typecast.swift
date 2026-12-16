import ArgumentParser
import Foundation
import TypecastCore

@main
struct Typecast: ParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Generate Swift Codable types from JSON examples.",
        discussion: "Reads a file, or standard input when no file is given. Pass several examples of the same API response to sharpen optionality.")

    @Argument(help: "JSON files. Omit to read standard input.") var files: [String] = []
    @Option(name: .shortAndLong, help: "Name of the top-level type.") var name = "Root"
    @Flag(help: "Use var instead of let.") var mutable = false
    @Flag(name: .customLong("public"), help: "Mark types and properties public.") var isPublic = false
    @Flag(help: "Keep ISO 8601 date strings as String instead of Date.") var noDates = false

    mutating func run() throws {
        var options = Options()
        options.rootName = name
        options.mutable = mutable
        options.isPublic = isPublic
        options.detectDates = !noDates

        let inputs: [String] = files.isEmpty
            ? [String(decoding: FileHandle.standardInput.readDataToEndOfFile(), as: UTF8.self)]
            : try files.map { try String(contentsOfFile: $0, encoding: .utf8) }
        // Several files are treated as examples of the same document: wrap them in an array and use the element type.
        let json = inputs.count == 1 ? inputs[0] : "[" + inputs.joined(separator: ",") + "]"
        do {
            var source = try Generator.swift(from: json, options: options)
            if inputs.count > 1 {
                source = source.replacingOccurrences(of: "\ntypealias \(name) = [\(name)Item]\n", with: "")
                    .replacingOccurrences(of: "struct \(name)Item:", with: "struct \(name):")
            }
            print(source, terminator: "")
        } catch {
            FileHandle.standardError.write(Data("typecast: invalid JSON at \(error)\n".utf8))
            throw ExitCode.failure
        }
    }
}
