import Foundation

/// 비밀값과 개인정보를 이 컴퓨터 안에서만 가린다. 규칙 기반이라 놓치는 값이 있을 수 있다.
public enum Redactor {
    public struct Result: Sendable, Equatable {
        public var text: String
        public var counts: [String: Int]
        public var total: Int { counts.values.reduce(0, +) }
    }

    private struct Rule {
        let label: String
        let regex: NSRegularExpression
        let group: Int
        let check: (@Sendable (String) -> Bool)?
        init(_ label: String, _ pattern: String, group: Int = 0, check: (@Sendable (String) -> Bool)? = nil) {
            self.label = label
            self.regex = try! NSRegularExpression(pattern: pattern)
            self.group = group
            self.check = check
        }
    }

    private static let secretWord =
        #"(?:password|passwd|pwd|secret|token(?!s)|api[_-]?key|access[_-]?key|private[_-]?key|credential|authorization|cookie)"#

    // 앞의 규칙이 가린 자리는 뒤의 규칙이 다시 건드리지 않는다.
    private static let rules: [Rule] = [
        Rule("개인키", #"-----BEGIN [A-Z ]*PRIVATE KEY-----[\s\S]*?(?:-----END [A-Z ]*PRIVATE KEY-----|\z)"#),
        // HAR의 {"name": "Cookie", "value": "..."} 꼴
        Rule("비밀값", #"(?i)"name"\s*:\s*"[^"\n]*"# + secretWord + #"[^"\n]*"\s*,\s*"value"\s*:\s*"((?:\\.|[^"\\\n])+)""#, group: 1),
        Rule("비밀값", #"(?im)^[ \t>]*(?:set-cookie|cookie|(?:proxy-)?authorization)[ \t]*:[ \t]*([^\r\n]+)"#, group: 1),
        Rule("비밀값", #"(?i)"# + secretWord + #"[\w.-]*["']?\s*[:=]\s*"((?:\\.|[^"\\\n])+)""#, group: 1),
        Rule("비밀값", #"(?i)"# + secretWord + #"[\w.-]*["']?\s*[:=]\s*'([^'\n]+)'"#, group: 1),
        Rule("비밀값", #"(?i)"# + secretWord + #"[\w.-]*["']?[ \t]*[:=][ \t]*([^\s"',;&\[{][^\s"',;&]*)"#, group: 1),
        Rule("비밀값", #"(?i)\b(?:bearer|basic)[ \t]+([A-Za-z0-9._~+/=-]{8,})"#, group: 1),
        Rule("비밀값", #"\beyJ[A-Za-z0-9_-]{5,}\.[A-Za-z0-9_-]{5,}\.[A-Za-z0-9_-]*"#),
        Rule("비밀값", #"\b(?:AKIA|ASIA)[A-Z0-9]{16}\b"#),
        Rule("비밀값", #"\b(?:gh[pousr]_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,}|glpat-[A-Za-z0-9_-]{16,}|sk-[A-Za-z0-9_-]{16,}|xox[abeoprs]-[A-Za-z0-9-]{10,}|AIza[A-Za-z0-9_-]{30,})"#),
        Rule("비밀값", #"[a-zA-Z][a-zA-Z0-9+.-]*://[^\s/:@"']*:([^\s/@"']+)@"#, group: 1),
        Rule("이메일", #"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}"#),
        Rule("주민번호", #"(?<!\d)\d{2}(?:0[1-9]|1[0-2])(?:0[1-9]|[12]\d|3[01])-[1-8]\d{6}(?!\d)"#),
        Rule("카드번호", #"(?<![\d-])\d{4}[ -]?\d{4}[ -]?\d{4}[ -]?\d{4}(?![\d-])"#, check: { luhn($0) }),
        Rule("사업자번호", #"(?<![\d-])\d{3}-\d{2}-\d{5}(?![\d-])"#),
        Rule("전화번호", #"(?<![\d-])(?:\+82[ -]?|0)1[016789][ -]?\d{3,4}[ -]?\d{4}(?![\d-])"#),
    ]

    /// 같은 값은 같은 번호로 바꿔, 가린 뒤에도 흐름을 따라갈 수 있게 한다.
    public static func redact(_ input: String) -> Result {
        var text = input
        var numbers: [String: [String: Int]] = [:]
        var counts: [String: Int] = [:]
        for rule in rules {
            let source = text as NSString
            let output = NSMutableString(string: text)
            let label = Localizer.translate(rule.label)
            var edits: [(NSRange, String)] = []
            for match in rule.regex.matches(in: text, range: NSRange(location: 0, length: source.length)) {
                let range = match.range(at: rule.group)
                guard range.location != NSNotFound, range.length > 0 else { continue }
                let value = source.substring(with: range)
                if value.hasPrefix("[") && value.hasSuffix("]") && value.contains(" #") { continue }
                if let check = rule.check, !check(value) { continue }
                let known = numbers[rule.label, default: [:]]
                let number = known[value] ?? known.count + 1
                numbers[rule.label, default: [:]][value] = number
                edits.append((range, "[\(label) #\(number)]"))
                counts[label, default: 0] += 1
            }
            for (range, replacement) in edits.reversed() { output.replaceCharacters(in: range, with: replacement) }
            text = output as String
        }
        return Result(text: text, counts: counts)
    }

    static func luhn(_ value: String) -> Bool {
        let digits = value.compactMap(\.wholeNumberValue)
        guard digits.count == 16 else { return false }
        let sum = digits.reversed().enumerated().reduce(0) { sum, item in
            let doubled = item.element * (item.offset % 2 == 1 ? 2 : 1)
            return sum + (doubled > 9 ? doubled - 9 : doubled)
        }
        return sum % 10 == 0
    }

    /// UTF-8이 아니면 한국어 윈도우 글자표(CP949)로 읽는다. 글자가 아닌 파일은 거절한다.
    static func decode(_ data: Data) throws -> String {
        let bytes = [UInt8](data.prefix(3))
        if bytes.starts(with: [0xFF, 0xFE]) || bytes.starts(with: [0xFE, 0xFF]),
           let text = String(data: data, encoding: .utf16) { return text }
        if data.prefix(8192).contains(0) { throw FileDunkError(L("글자로 된 파일이 아닙니다")) }
        if let text = String(data: data, encoding: .utf8) { return text }
        let cp949 = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(
            CFStringEncoding(CFStringEncodings.dosKorean.rawValue)))
        if let text = String(data: data, encoding: cp949) { return text }
        throw FileDunkError(L("글자 인코딩을 알 수 없습니다"))
    }
}
