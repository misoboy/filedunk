import Foundation

public enum Language: String, Codable, Sendable, CaseIterable {
    case korean = "ko", english = "en"
    /// 언어 이름은 그 언어로 적는다.
    public var label: String { self == .korean ? "\u{D55C}\u{AD6D}\u{C5B4}" : "English" }
}

/// 원문은 한국어이고 영어는 `English.table`에서 찾는다. 빠진 번역은 테스트가 잡는다.
public enum Localizer {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var stored = Language.korean

    public static var language: Language {
        get { lock.lock(); defer { lock.unlock() }; return stored }
        set { lock.lock(); stored = newValue; lock.unlock() }
    }

    /// 고르지 않았으면 맥의 언어를 따른다. 한국어가 아니면 영어.
    public static func resolve(_ choice: Language?, preferred: [String] = Locale.preferredLanguages) -> Language {
        choice ?? ((preferred.first ?? "en").lowercased().hasPrefix("ko") ? .korean : .english)
    }

    public static func translate(_ korean: String) -> String {
        language == .english ? English.table[korean] ?? korean : korean
    }
}

/// `L("파일 \(count)개")`의 키는 `"파일 {}개"`가 된다. 영어에서 순서가 바뀌면 `{2} {1}`처럼 번호를 쓴다.
public struct Phrase: ExpressibleByStringInterpolation {
    public struct StringInterpolation: StringInterpolationProtocol {
        var key = ""
        var values: [String] = []
        public init(literalCapacity: Int, interpolationCount: Int) {}
        public mutating func appendLiteral(_ literal: String) { key += literal }
        public mutating func appendInterpolation<T>(_ value: T) { key += "{}"; values.append(String(describing: value)) }
    }
    let key: String
    let values: [String]
    public init(stringLiteral value: String) { key = value; values = [] }
    public init(stringInterpolation: StringInterpolation) { key = stringInterpolation.key; values = stringInterpolation.values }
}

public func L(_ phrase: Phrase) -> String { fill(Localizer.translate(phrase.key), phrase.values) }

/// 값 안에 {} 가 들어 있어도 다시 바꾸지 않도록 앞에서부터 한 번만 훑는다.
private func fill(_ template: String, _ values: [String]) -> String {
    guard !values.isEmpty else { return template }
    var output = "", rest = Substring(template), next = 0
    while let open = rest.firstIndex(of: "{"), let close = rest[open...].firstIndex(of: "}") {
        let inside = rest[rest.index(after: open)..<close]
        let index = inside.isEmpty ? next : (Int(inside) ?? 0) - 1
        output += rest[..<open]
        output += values.indices.contains(index) ? values[index] : String(rest[open...close])
        next += 1
        rest = rest[rest.index(after: close)...]
    }
    return output + rest
}
