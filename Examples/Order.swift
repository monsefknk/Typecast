import Foundation

struct Order: Codable, Hashable, Sendable {
    let orderID: Int
    let createdAt: Date
    let status: String
    let total: Double
    let customer: Customer
    let items: [Item]
    let trackingURL: URL
    let notes: [JSONValue]
    let `default`: Bool

    enum CodingKeys: String, CodingKey {
        case orderID = "order_id"
        case createdAt = "created_at"
        case status
        case total
        case customer
        case items
        case trackingURL = "tracking_url"
        case notes
        case `default`
    }
}

struct Customer: Codable, Hashable, Sendable {
    let id: UUID
    let name: String
    let email: String
    let phone: JSONValue?
}

struct Item: Codable, Hashable, Sendable {
    let sku: String
    let name: String
    let qty: Int
    let price: Double
    let giftWrap: Bool?

    enum CodingKeys: String, CodingKey {
        case sku
        case name
        case qty
        case price
        case giftWrap = "gift_wrap"
    }
}

/// Used where the examples disagree on a type, or never showed one.
enum JSONValue: Codable, Hashable, Sendable {
    case null, bool(Bool), number(Double), string(String), array([JSONValue]), object([String: JSONValue])

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let v = try? c.decode(Bool.self) { self = .bool(v) }
        else if let v = try? c.decode(Double.self) { self = .number(v) }
        else if let v = try? c.decode(String.self) { self = .string(v) }
        else if let v = try? c.decode([JSONValue].self) { self = .array(v) }
        else { self = .object(try c.decode([String: JSONValue].self)) }
    }

    func encode(to encoder: Encoder) throws {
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

// Decode with: let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
