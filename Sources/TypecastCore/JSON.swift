/// A JSON value that keeps object key order and remembers whether a number was written
/// as an integer — two things `JSONSerialization` throws away.
public indirect enum JSON: Equatable, Sendable {
    case null
    case bool(Bool)
    case number(String, isInteger: Bool)
    case string(String)
    case array([JSON])
    case object([(String, JSON)])

    public static func == (a: JSON, b: JSON) -> Bool {
        switch (a, b) {
        case (.null, .null): true
        case let (.bool(x), .bool(y)): x == y
        case let (.number(x, i), .number(y, j)): x == y && i == j
        case let (.string(x), .string(y)): x == y
        case let (.array(x), .array(y)): x == y
        case let (.object(x), .object(y)): x.count == y.count && zip(x, y).allSatisfy { $0.0 == $1.0 && $0.1 == $1.1 }
        default: false
        }
    }
}

public struct JSONError: Error, Equatable, CustomStringConvertible {
    public var message: String
    public var line: Int
    public var column: Int
    public var description: String { "line \(line), column \(column): \(message)" }
}

/// A small recursive-descent JSON parser (RFC 8259) that reports errors with line and column.
public struct JSONParser {
    private let bytes: [UInt8]
    private var i = 0

    public static func parse(_ text: String) throws(JSONError) -> JSON {
        var parser = JSONParser(bytes: Array(text.utf8))
        parser.skipWhitespace()
        let value = try parser.value(depth: 0)
        parser.skipWhitespace()
        guard parser.i == parser.bytes.count else { throw parser.error("Unexpected text after the JSON value") }
        return value
    }

    private init(bytes: [UInt8]) { self.bytes = bytes }

    private var peek: UInt8? { i < bytes.count ? bytes[i] : nil }

    private mutating func value(depth: Int) throws(JSONError) -> JSON {
        guard depth < 512 else { throw error("Nesting is too deep") }
        switch peek {
        case UInt8(ascii: "{"): return try object(depth: depth)
        case UInt8(ascii: "["): return try array(depth: depth)
        case UInt8(ascii: "\""): return .string(try string())
        case UInt8(ascii: "t"): try literal("true"); return .bool(true)
        case UInt8(ascii: "f"): try literal("false"); return .bool(false)
        case UInt8(ascii: "n"): try literal("null"); return .null
        case let c? where c == UInt8(ascii: "-") || (c >= 48 && c <= 57): return try number()
        case nil: throw error("Unexpected end of input")
        default: throw error("Unexpected character “\(Character(UnicodeScalar(peek!)))”")
        }
    }

    private mutating func object(depth: Int) throws(JSONError) -> JSON {
        i += 1; skipWhitespace()
        var fields: [(String, JSON)] = []
        if peek == UInt8(ascii: "}") { i += 1; return .object(fields) }
        while true {
            guard peek == UInt8(ascii: "\"") else { throw error("Expected a key in quotes") }
            let key = try string()
            skipWhitespace()
            guard peek == UInt8(ascii: ":") else { throw error("Expected “:” after key “\(key)”") }
            i += 1; skipWhitespace()
            fields.append((key, try value(depth: depth + 1)))
            skipWhitespace()
            if peek == UInt8(ascii: ",") { i += 1; skipWhitespace(); continue }
            if peek == UInt8(ascii: "}") { i += 1; return .object(fields) }
            throw error("Expected “,” or “}” in object")
        }
    }

    private mutating func array(depth: Int) throws(JSONError) -> JSON {
        i += 1; skipWhitespace()
        var items: [JSON] = []
        if peek == UInt8(ascii: "]") { i += 1; return .array(items) }
        while true {
            items.append(try value(depth: depth + 1))
            skipWhitespace()
            if peek == UInt8(ascii: ",") { i += 1; skipWhitespace(); continue }
            if peek == UInt8(ascii: "]") { i += 1; return .array(items) }
            throw error("Expected “,” or “]” in array")
        }
    }

    private mutating func string() throws(JSONError) -> String {
        i += 1
        var out: [UInt8] = []
        while let c = peek {
            i += 1
            switch c {
            case UInt8(ascii: "\""): return String(decoding: out, as: UTF8.self)
            case UInt8(ascii: "\\"):
                guard let e = peek else { break }
                i += 1
                switch e {
                case UInt8(ascii: "n"): out.append(10)
                case UInt8(ascii: "t"): out.append(9)
                case UInt8(ascii: "r"): out.append(13)
                case UInt8(ascii: "b"): out.append(8)
                case UInt8(ascii: "f"): out.append(12)
                case UInt8(ascii: "u"):
                    var scalar = try hex4()
                    if (0xD800..<0xDC00).contains(scalar), peek == UInt8(ascii: "\\") {
                        i += 2
                        let low = try hex4()
                        scalar = 0x10000 + ((scalar - 0xD800) << 10) + (low - 0xDC00)
                    }
                    out.append(contentsOf: Array(String(UnicodeScalar(scalar).map(Character.init) ?? "\u{FFFD}").utf8))
                default: out.append(e)
                }
            case 0..<0x20: i -= 1; throw error("Control character in string")
            default: out.append(c)
            }
        }
        throw error("Unterminated string")
    }

    private mutating func hex4() throws(JSONError) -> UInt32 {
        guard i + 4 <= bytes.count, let v = UInt32(String(decoding: bytes[i..<i + 4], as: UTF8.self), radix: 16) else {
            throw error("Invalid \\u escape")
        }
        i += 4
        return v
    }

    private mutating func number() throws(JSONError) -> JSON {
        let start = i
        var isInteger = true
        if peek == UInt8(ascii: "-") { i += 1 }
        func digits(_ p: inout JSONParser) -> Int { var n = 0; while let c = p.peek, c >= 48 && c <= 57 { p.i += 1; n += 1 }; return n }
        guard digits(&self) > 0 else { throw error("Expected digits") }
        if peek == UInt8(ascii: ".") { i += 1; isInteger = false; guard digits(&self) > 0 else { throw error("Expected digits after “.”") } }
        if peek == UInt8(ascii: "e") || peek == UInt8(ascii: "E") {
            i += 1; isInteger = false
            if peek == UInt8(ascii: "+") || peek == UInt8(ascii: "-") { i += 1 }
            guard digits(&self) > 0 else { throw error("Expected exponent digits") }
        }
        return .number(String(decoding: bytes[start..<i], as: UTF8.self), isInteger: isInteger)
    }

    private mutating func literal(_ word: String) throws(JSONError) {
        let w = Array(word.utf8)
        guard i + w.count <= bytes.count, Array(bytes[i..<i + w.count]) == w else { throw error("Expected “\(word)”") }
        i += w.count
    }

    private mutating func skipWhitespace() {
        while let c = peek, c == 32 || c == 9 || c == 10 || c == 13 { i += 1 }
    }

    private func error(_ message: String) -> JSONError {
        var line = 1, column = 1
        for b in bytes[0..<min(i, bytes.count)] { if b == 10 { line += 1; column = 1 } else if b & 0xC0 != 0x80 { column += 1 } }
        return JSONError(message: message, line: line, column: column)
    }
}
