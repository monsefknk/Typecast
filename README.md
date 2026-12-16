# Typecast 🪄 — JSON in, Swift `Codable` out

[![CI](https://github.com/monsefknk/Typecast/actions/workflows/ci.yml/badge.svg)](https://github.com/monsefknk/Typecast/actions/workflows/ci.yml)
![Swift 6](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)
![macOS](https://img.shields.io/badge/macOS-13%2B-black?logo=apple)
![No dependencies in core](https://img.shields.io/badge/core-zero%20dependencies-brightgreen)
![License](https://img.shields.io/badge/license-MIT-lightgrey)

Paste an API response, get Swift models that compile and decode it on the first try.

```bash
typecast order.json --name Order > Order.swift
curl -s https://api.example.com/me | typecast --name Me
typecast page1.json page2.json page3.json --name Post   # several examples → better optionality
```

## What it infers

| JSON | Swift |
|---|---|
| `"order_id": 10482` | `let orderID: Int` + a `CodingKeys` entry |
| `1` in one example, `2.5` in another | `Double` |
| a key missing from some objects, or `null` | an optional |
| `"2026-12-16T09:41:00Z"` | `Date` (ISO 8601, with or without fractional seconds) |
| `"https://…"` / a UUID string | `URL` / `UUID` |
| `"items": [{…}, {…}]` | `[Item]`, with fields merged across every element |
| `"categories"`, `"people"` | `[Category]`, `[Person]` (singularized) |
| `"default"`, `"class"` | `` `default` ``, `` `class` `` |
| values that disagree | a small `JSONValue` enum, included only when needed |

Real output for [`Examples/order.json`](Examples/order.json) is in [`Examples/Order.swift`](Examples/Order.swift).
That file was compiled with `swiftc -swift-version 6` and decoded the original JSON successfully.

## How it works

1. **A hand-written JSON parser** (`JSONParser`), because `JSONSerialization` loses key order and can't tell
   `1` from `1.0`. Errors carry a line and column: `invalid JSON at line 2, column 1: Expected “,” or “]” in array`.
2. **Shape inference**: each value becomes a `Shape`; shapes from different examples are combined by
   `Shape.merge`, a small lattice (`never` < concrete types < `mixed`, with `int ⊔ double = double` and
   optionality spreading upward).
3. **Code generation** walks the shape depth-first, naming types from their keys, resolving collisions
   (`Item`, `Item2`), and emitting `CodingKeys` only when a property name differs from its key.

```bash
swift test      # 11 test functions, 26 cases
```

## Install

```bash
git clone https://github.com/monsefknk/Typecast.git && cd Typecast
swift build -c release && cp .build/release/typecast /usr/local/bin/
```

## License

MIT — see [LICENSE](LICENSE).
