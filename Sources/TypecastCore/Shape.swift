import Foundation

/// What we know about a value's type after looking at one or more examples.
public indirect enum Shape: Equatable, Sendable {
    case never          // an empty array's element: no examples yet
    case null
    case bool
    case int
    case double
    case string(StringKind)
    case array(Shape)
    case object(ObjectShape)
    case mixed          // examples disagree (e.g. a string and a number)
    case optional(Shape)

    public enum StringKind: Equatable, Sendable { case plain, date, url, uuid }

    public init(_ json: JSON) {
        switch json {
        case .null: self = .null
        case .bool: self = .bool
        case .number(_, let isInteger): self = isInteger ? .int : .double
        case .string(let s): self = .string(StringKind.detect(s))
        case .array(let items): self = .array(items.map(Shape.init).reduce(.never, Shape.merge))
        case .object(let fields): self = .object(ObjectShape(fields: fields.map { ($0.0, Shape($0.1)) }))
        }
    }

    var isOptional: Bool { if case .optional = self { true } else { self == .null } }
    var unwrapped: Shape { if case .optional(let s) = self { s } else { self } }

    /// Combines what two examples say about the same position.
    public static func merge(_ a: Shape, _ b: Shape) -> Shape {
        switch (a, b) {
        case (.never, let x), (let x, .never): return x
        case (.null, .null): return .null
        case (.null, let x), (let x, .null): return x.isOptional ? x : .optional(x)
        case let (.optional(x), y), let (y, .optional(x)):
            let m = merge(x, y.unwrapped)
            return m.isOptional ? m : .optional(m)
        case (.int, .double), (.double, .int): return .double
        case let (.string(x), .string(y)): return .string(x == y ? x : .plain)
        case let (.array(x), .array(y)): return .array(merge(x, y))
        case let (.object(x), .object(y)): return .object(x.merged(with: y))
        default: return a == b ? a : .mixed
        }
    }
}

public struct ObjectShape: Equatable, Sendable {
    /// Ordered as first seen. A field missing from some examples becomes optional.
    public var fields: [(key: String, shape: Shape)]

    public init(fields: [(String, Shape)]) { self.fields = fields.map { (key: $0.0, shape: $0.1) } }

    public static func == (a: ObjectShape, b: ObjectShape) -> Bool {
        a.fields.count == b.fields.count && zip(a.fields, b.fields).allSatisfy { $0.key == $1.key && $0.shape == $1.shape }
    }

    func merged(with other: ObjectShape) -> ObjectShape {
        var out = self
        let otherKeys = Set(other.fields.map(\.key))
        for (n, field) in out.fields.enumerated() where !otherKeys.contains(field.key) {
            out.fields[n].shape = field.shape.isOptional ? field.shape : .optional(field.shape)
        }
        for field in other.fields {
            if let n = out.fields.firstIndex(where: { $0.key == field.key }) {
                out.fields[n].shape = Shape.merge(out.fields[n].shape, field.shape)
            } else {
                out.fields.append((key: field.key, shape: field.shape.isOptional ? field.shape : .optional(field.shape)))
            }
        }
        return out
    }
}

extension Shape.StringKind {
    nonisolated(unsafe) private static let iso = ISO8601DateFormatter()
    nonisolated(unsafe) private static let isoFractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f
    }()

    static func detect(_ s: String) -> Self {
        if s.count >= 20, iso.date(from: s) != nil || isoFractional.date(from: s) != nil { return .date }
        if s.count == 36, UUID(uuidString: s) != nil { return .uuid }
        if s.hasPrefix("http://") || s.hasPrefix("https://"), URL(string: s)?.host != nil { return .url }
        return .plain
    }
}
