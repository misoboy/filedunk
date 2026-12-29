import Foundation

/// 결과 글의 구성을 고정한다. 에이전트에게 구성을 알려 주고, 저장할 때 지켰는지 확인한다.
public enum ResultFormat {
    static func instruction(_ action: FileDunkAction) -> String {
        var lines: [String] = []
        if !action.states.isEmpty {
            let choices = action.states.joined(separator: " / ")
            lines.append(L("첫 줄은 `\(L("상태")): 판정` 한 줄이다. 판정은 다음 중 하나만 그대로 쓴다: \(choices)"))
        }
        if !action.sections.isEmpty {
            lines.append(L("아래 제목을 글자와 순서 그대로 모두 쓴다. 다른 `##` 제목은 더하지 않는다. 쓸 내용이 없는 제목 아래에는 없음이라고 적는다."))
            lines += action.sections.map { "## " + $0 }
        }
        return lines.isEmpty ? "" : "\n\n" + L("결과 구성(반드시 지킨다):") + "\n" + lines.joined(separator: "\n")
    }

    struct Check: Equatable {
        var state: String?
        /// 정해진 구성과 다른 점. 다 지켰으면 nil.
        var issue: String?
    }

    static func check(_ text: String, _ action: FileDunkAction) -> Check {
        let marks = CharacterSet(charactersIn: "#*_`:. ").union(.whitespaces)
        var headings: [String] = []
        var first: String?
        var fenced = false
        for raw in text.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if first == nil, !line.isEmpty { first = line }
            if line.hasPrefix("```") || line.hasPrefix("~~~") { fenced.toggle(); continue }
            if !fenced, line.hasPrefix("#") { headings.append(line.trimmingCharacters(in: marks)) }
        }
        var state: String?
        var missing: [String] = []
        if !action.states.isEmpty {
            let parts = (first ?? "").split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: marks) }
            if parts.count == 2, parts[0] == L("상태") { state = action.states.first { $0.trimmingCharacters(in: marks) == parts[1] } }
            if state == nil { missing.append(L("상태")) }
        }
        let places = action.sections.map { title in headings.firstIndex(of: title.trimmingCharacters(in: marks)) }
        missing += zip(action.sections, places).filter { $0.1 == nil }.map(\.0)
        if !missing.isEmpty {
            let names = missing.joined(separator: ", ")
            return Check(state: state, issue: L("빠진 항목: \(names)"))
        }
        let order = places.compactMap { $0 }
        return Check(state: state, issue: order == order.sorted() ? nil : L("항목 순서가 정해진 것과 다름"))
    }
}
