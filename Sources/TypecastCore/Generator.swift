public struct Options: Sendable {
    public var rootName = "Root"
    public var mutable = false
    public var isPublic = false
    public var detectDates = true
    public init() {}
}

/// Turns a Shape into Swift source: one `Codable` struct per distinct object, nested types first.
public struct Generator {
    let options: Options
    private var structs: [(name: String, body: String)] = []
    private var usedNames: Set<String> = []
    private var needsJSONValue = false

    public static func swift(from json: String, options: Options = Options()) throws(JSONError) -> String {
        let shape = Shape(try JSONParser.parse(json))
        var g = Generator(options: options)
        return g.render(shape)
    }

    init(options: Options) { self.options = options }

    mutating func render(_ shape: Shape) -> String {
        var header = "import Foundation\n"
        switch shape.unwrapped {
        case .object(let object):
            _ = declare(object, preferred: options.rootName)
        case .array(let element):
            let type = typeName(element, preferred: options.rootName + "Item")
            header += "\n\(access)typealias \(Naming.typeName(options.rootName)) = [\(type)]\n"
        default:
            header += "\n// The top-level value is not an object or array, so there is nothing to generate.\n"
        }
        var out = header
        for s in structs { out += "\n" + s.body }
        if needsJSONValue { out += "\n" + Self.jsonValue(access: access) }
        if options.detectDates && out.contains(": Date") {
            out += "\n// Decode with: let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601\n"
        }
        return out
    }

    private var access: String { options.isPublic ? "public " : "" }

    private mutating func declare(_ object: ObjectShape, preferred: String) -> String {
        var name = Naming.typeName(preferred)
        if usedNames.contains(name) {
            var n = 2
            while usedNames.contains(name + "\(n)") { n += 1 }
            name += "\(n)"
        }
        usedNames.insert(name)
        let index = structs.count
        structs.append((name, ""))   // reserve the slot so the root comes first

        var properties: [String] = []
        var keys: [(property: String, key: String)] = []
        var takenProperties: Set<String> = []
        for field in object.fields {
            var property = Naming.propertyName(field.key)
            while takenProperties.contains(property) { property += "_" }
            takenProperties.insert(property)
            let optional = field.shape.isOptional
            var type = typeName(field.shape.unwrapped, preferred: field.key)
            if optional { type += "?" }
            properties.append("    \(access)\(options.mutable ? "var" : "let") \(Naming.escaped(property)): \(type)")
            keys.append((property, field.key))
        }

        var body = "\(access)struct \(name): Codable, Hashable, Sendable {\n" + properties.joined(separator: "\n") + "\n"
        if keys.contains(where: { $0.property != $0.key }) {
            body += "\n    enum CodingKeys: String, CodingKey {\n"
            for k in keys {
                body += k.property == k.key ? "        case \(Naming.escaped(k.property))\n" : "        case \(Naming.escaped(k.property)) = \"\(k.key.replacingOccurrences(of: "\"", with: "\\\""))\"\n"
            }
            body += "    }\n"
        }
        body += "}\n"
        structs[index].body = body
        return name
    }

    private mutating func typeName(_ shape: Shape, preferred: String) -> String {
        switch shape {
        case .never, .null, .mixed: needsJSONValue = true; return "JSONValue"
        case .bool: return "Bool"
        case .int: return "Int"
        case .double: return "Double"
        case .string(let kind):
            switch kind {
            case .date where options.detectDates: return "Date"
            case .url: return "URL"
            case .uuid: return "UUID"
            default: return "String"
            }
        case .array(let element):
            let inner = typeName(element.unwrapped, preferred: Naming.singular(preferred))
            return "[\(inner)\(element.isOptional && element != .null ? "?" : "")]"
        case .object(let object):
            if object.fields.isEmpty { return "[String: JSONValue]".also { needsJSONValue = true } }
            return declare(object, preferred: preferred)
        case .optional(let inner): return typeName(inner, preferred: preferred) + "?"
        }
    }

    static func jsonValue(access: String) -> String {
        """
        /// Used where the examples disagree on a type, or never showed one.
        \(access)enum JSONValue: Codable, Hashable, Sendable {
            case null, bool(Bool), number(Double), string(String), array([JSONValue]), object([String: JSONValue])

            \(access)init(from decoder: Decoder) throws {
                let c = try decoder.singleValueContainer()
                if c.decodeNil() { self = .null }
                else if let v = try? c.decode(Bool.self) { self = .bool(v) }
                else if let v = try? c.decode(Double.self) { self = .number(v) }
                else if let v = try? c.decode(String.self) { self = .string(v) }
                else if let v = try? c.decode([JSONValue].self) { self = .array(v) }
                else { self = .object(try c.decode([String: JSONValue].self)) }
            }

            \(access)func encode(to encoder: Encoder) throws {
                var c = encoder.singleValueContainer()
                switch self {
                case .null: try c.encodeNil()
                case .bool(let v): try c.encode(v)
                case .number(let v): try c.encode(v)
                case .string(let v): try c.encode(v)
                case .array(let v): try c.encode(v)
                case .object(let v): try c.encode(v)
                }
            }
        }

        """
    }
}

extension String {
    fileprivate func also(_ f: () -> Void) -> String { f(); return self }
}

enum Naming {
    static let keywords: Set<String> = ["associatedtype", "class", "deinit", "enum", "extension", "fileprivate", "func", "import", "init",
        "inout", "internal", "let", "open", "operator", "private", "protocol", "public", "static", "struct", "subscript", "typealias",
        "var", "break", "case", "continue", "default", "defer", "do", "else", "fallthrough", "for", "guard", "if", "in", "repeat",
        "return", "switch", "where", "while", "as", "catch", "false", "is", "nil", "rethrows", "super", "self", "Self", "throw",
        "throws", "true", "try", "Type", "Protocol", "any", "some"]

    /// Splits "user_id", "userID", "user-id" and "User Id" into ["user", "id"].
    static func words(_ key: String) -> [String] {
        var words: [String] = [], current = ""
        let chars = Array(key)
        for (n, c) in chars.enumerated() {
            guard c.isLetter || c.isNumber else { if !current.isEmpty { words.append(current); current = "" }; continue }
            let prev = n > 0 ? chars[n - 1] : nil, next = n + 1 < chars.count ? chars[n + 1] : nil
            let boundary = c.isUppercase && !current.isEmpty && (prev?.isLowercase == true || prev?.isNumber == true || next?.isLowercase == true)
            if boundary { words.append(current); current = "" }
            current.append(c)
        }
        if !current.isEmpty { words.append(current) }
        return words
    }

    static func propertyName(_ key: String) -> String {
        let w = words(key)
        guard let first = w.first else { return "value" }
        var name = first.lowercased() + w.dropFirst().map(capitalize).joined()
        if name.first?.isNumber == true { name = "_" + name }
        return name
    }

    static func typeName(_ key: String) -> String {
        var name = words(key).map(capitalize).joined()
        if name.isEmpty { name = "Item" }
        if name.first?.isNumber == true { name = "T" + name }
        return name
    }

    static func capitalize(_ word: String) -> String {
        let upper = ["id", "url", "uuid", "api", "html", "json", "ip"]
        if upper.contains(word.lowercased()) { return word.uppercased() }
        return word.prefix(1).uppercased() + word.dropFirst().lowercased()
    }

    static func escaped(_ name: String) -> String { keywords.contains(name) ? "`\(name)`" : name }

    /// "users" → "user", "categories" → "category", "addresses" → "address".
    static func singular(_ word: String) -> String {
        let lower = word.lowercased()
        let irregular = ["people": "person", "children": "child", "men": "man", "women": "woman", "data": "datum", "news": "news", "series": "series"]
        if let i = irregular[lower] { return lower == word ? i : i.capitalized }
        if lower.hasSuffix("ies"), word.count > 4 { return String(word.dropLast(3)) + "y" }
        if lower.hasSuffix("sses") || lower.hasSuffix("xes") || lower.hasSuffix("ches") || lower.hasSuffix("shes") { return String(word.dropLast(2)) }
        if lower.hasSuffix("s"), !lower.hasSuffix("ss"), !lower.hasSuffix("us"), word.count > 2 { return String(word.dropLast()) }
        return word + "Item"
    }
}
