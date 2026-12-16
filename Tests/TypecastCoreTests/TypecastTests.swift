import Testing
@testable import TypecastCore

@Suite struct ParserTests {
    @Test func keepsKeyOrderAndIntegerness() throws {
        let json = try JSONParser.parse(#"{"z": 1, "a": 1.0, "m": -2e3}"#)
        #expect(json == .object([("z", .number("1", isInteger: true)), ("a", .number("1.0", isInteger: false)), ("m", .number("-2e3", isInteger: false))]))
    }

    @Test func escapesAndSurrogatePairs() throws {
        #expect(try JSONParser.parse(#""a\"b\né😀""#) == .string("a\"b\né😀"))
    }

    @Test(arguments: [
        ("{\"a\": 1,}", 1, 9, "Expected a key in quotes"),
        ("[1, 2\n  3]", 2, 3, "Expected “,” or “]” in array"),
        ("{\"a\" 1}", 1, 6, "Expected “:” after key “a”"),
        ("tru", 1, 1, "Expected “true”"),
        ("\"open", 1, 6, "Unterminated string"),
    ])
    func errorsHavePositions(text: String, line: Int, column: Int, message: String) {
        #expect(throws: JSONError(message: message, line: line, column: column)) { try JSONParser.parse(text) }
    }
}

@Suite struct InferenceTests {
    @Test func mergesArrayOfObjects() throws {
        let shape = Shape(try JSONParser.parse(#"[{"id": 1, "score": 2}, {"id": 2, "score": 2.5, "nick": null}, {"id": 3, "nick": "x"}]"#))
        guard case .array(.object(let o)) = shape else { Issue.record("expected array of objects"); return }
        #expect(o.fields.map(\.key) == ["id", "score", "nick"])
        #expect(o.fields[0].shape == .int)
        #expect(o.fields[1].shape == .optional(.double))        // int + double → double, missing once → optional
        #expect(o.fields[2].shape == .optional(.string(.plain)))
    }

    @Test func detectsStringKinds() {
        #expect(Shape.StringKind.detect("2026-12-16T13:00:00Z") == .date)
        #expect(Shape.StringKind.detect("2026-12-16T13:00:00.123Z") == .date)
        #expect(Shape.StringKind.detect("https://swift.org/blog") == .url)
        #expect(Shape.StringKind.detect("6F9619FF-8B86-D011-B42D-00C04FC964FF") == .uuid)
        #expect(Shape.StringKind.detect("hello") == .plain)
    }

    @Test func disagreementBecomesMixed() throws {
        #expect(Shape(try JSONParser.parse(#"[1, "two"]"#)) == .array(.mixed))
    }
}

@Suite struct GeneratorTests {
    @Test func generatesNestedStructsWithCodingKeys() throws {
        let swift = try Generator.swift(from: #"{"user_id": 7, "profile": {"avatar_url": "https://x.io/a.png"}, "tags": ["a"], "default": true}"#)
        #expect(swift.contains("struct Root: Codable, Hashable, Sendable {"))
        #expect(swift.contains("    let userID: Int"))
        #expect(swift.contains("    let profile: Profile"))
        #expect(swift.contains("    let avatarURL: URL"))
        #expect(swift.contains("    let tags: [String]"))
        #expect(swift.contains("    let `default`: Bool"))
        #expect(swift.contains(#"case userID = "user_id""#))
        #expect(swift.firstRange(of: "struct Root")!.lowerBound < swift.firstRange(of: "struct Profile")!.lowerBound)
    }

    @Test func singularizesArrayElementTypes() throws {
        let swift = try Generator.swift(from: #"{"categories": [{"name": "x"}], "people": [{"name": "y"}]}"#)
        #expect(swift.contains("let categories: [Category]"))
        #expect(swift.contains("let people: [Person]"))
    }

    @Test func avoidsTypeNameCollisions() throws {
        let swift = try Generator.swift(from: #"{"item": {"a": 1}, "box": {"item": {"b": 2}}}"#)
        #expect(swift.contains("struct Item:") && swift.contains("struct Item2:"))
    }

    @Test func topLevelArrayBecomesTypealias() throws {
        let swift = try Generator.swift(from: #"[{"x": 1}]"#)
        #expect(swift.contains("typealias Root = [RootItem]"))
    }

    @Test(arguments: [("user_id", "userID"), ("userId", "userID"), ("HTTPStatus", "httpStatus"), ("first-name", "firstName"), ("2fa", "_2fa"), ("ID", "id")])
    func propertyNames(key: String, expected: String) {
        #expect(Naming.propertyName(key) == expected)
    }
}
