import Foundation
import Testing
@testable import FileDunkCore

private func url(_ name: String) -> URL { URL(fileURLWithPath: "/tmp/\(name)") }

private func tempFolder() throws -> URL {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("filedunk-test-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    return folder
}

private let redactAction = ActionLibrary.builtIn.first { $0.id == "redact" }!
private let agents = [
    AgentInfo(kind: .claude, status: .ready), AgentInfo(kind: .antigravity, status: .ready),
    AgentInfo(kind: .ollama, status: .ready, models: [.init("local")]), AgentInfo(kind: .grok, status: .needsLogin),
]

@Test func builtInActionsLoadAndMatch() {
    #expect(ActionLibrary.builtIn.count == ActionLibrary.builtInSources.count)
    let ids = { (names: [String]) in ActionLibrary.matching(names.map(url), in: ActionLibrary.builtIn).map(\.id) }
    #expect(ids(["app.log"]) == ["summary", "root-cause", "redact"])
    #expect(ids(["a.pdf"]) == ["summary", "translate", "todo"])
    #expect(ids(["a.pdf", "b.pdf"]) == ["summary", "translate", "todo", "compare"])
    #expect(ids(["a.swift"]) == ["summary", "review", "redact"])
    #expect(ids(["app.log", "shot.png"]) == ["summary", "root-cause"])
    #expect(ids(["a.zip"]).isEmpty)
    #expect(ActionLibrary.overLimit(ActionLibrary.builtIn).isEmpty)
}

@Test func sourceRoundTrips() throws {
    var all = ActionLibrary.builtIn
    all.append(FileDunkAction(id: "x", name: "내 것", kinds: [.pdf], extensions: ["log"], minFiles: 2, prompt: "첫 줄\n둘째 줄"))
    for action in all { #expect(try FileDunkAction.parse(action.source, id: action.id) == action) }
}

@Test func limitIsPerFileType() {
    let logs = (0..<8).map { FileDunkAction(id: "\($0)", name: "n", extensions: ["log"], prompt: "p") }
    #expect(ActionLibrary.overLimit(logs).isEmpty)
    #expect(ActionLibrary.overLimit(logs + [FileDunkAction(id: "p", name: "n", kinds: [.pdf], prompt: "p")]).isEmpty)
    #expect(ActionLibrary.overLimit(logs + [FileDunkAction(id: "t", name: "n", kinds: [.text], prompt: "p")]) == [".log"])
}

@Test func userActionsOverrideAndReportProblems() throws {
    let folder = try tempFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    try "---\nname: 내 요약\nmatch: .log\n---\n짧게".write(to: folder.appendingPathComponent("summary.md"), atomically: true, encoding: .utf8)
    try "설정 없음".write(to: folder.appendingPathComponent("broken.md"), atomically: true, encoding: .utf8)
    let loaded = ActionLibrary.load(userFolder: folder)
    #expect(loaded.actions.first?.name == "내 요약")
    #expect(loaded.actions.count == ActionLibrary.builtIn.count)
    #expect(loaded.problems.count == 1)
}

@Test func choosesAgentAndModelGlobally() throws {
    var settings = FileDunkSettings()
    #expect(try AgentChoice.resolve(settings: settings, agents: agents).agent.kind == .claude)
    settings.models = ["antigravity": "fast", "claude": "opus"]
    #expect(try AgentChoice.resolve(settings: settings, agents: agents).model == "opus")
    settings.defaultAgent = .antigravity
    #expect(try AgentChoice.resolve(settings: settings, agents: agents).model == "fast")
    settings.defaultAgent = .ollama
    #expect(try AgentChoice.resolve(settings: settings, agents: agents).model == "local")
    // 못 쓰는 에이전트를 골랐을 때 다른 곳으로 보내지 않는다.
    settings.defaultAgent = .grok
    #expect(throws: FileDunkError.self) { try AgentChoice.resolve(settings: settings, agents: agents) }
}

@Test func oldAgentFieldsAreIgnored() throws {
    let action = try FileDunkAction.parse("---\nname: 번역\nmatch: pdf\nagent: claude\nmodel: sonnet\n---\n번역", id: "t")
    #expect(!action.source.contains("agent:") && !action.source.contains("model:"))
}

@Test func settingsSurviveUnknownAndBrokenFiles() throws {
    let folder = try tempFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let file = folder.appendingPathComponent("settings.json")
    var settings = FileDunkSettings()
    settings.defaultAgent = .antigravity
    settings.order = ["redact", "summary"]
    try settings.save(file)
    #expect(FileDunkSettings.load(file) == settings)
    #expect(settings.arrange(ActionLibrary.builtIn).prefix(3).map(\.id) == ["redact", "summary", "root-cause"])
    try #"{"defaultAgent":"future"}"#.write(to: file, atomically: true, encoding: .utf8)
    #expect(FileDunkSettings.load(file) == FileDunkSettings())
    try "{".write(to: file, atomically: true, encoding: .utf8)
    _ = FileDunkSettings.load(file)
    #expect(FileManager.default.fileExists(atPath: folder.appendingPathComponent("settings.broken.json").path))
}

@Test func donutSlices() {
    let donut = DonutGeometry(inner: 40, outer: 150)
    #expect(donut.slice(dx: 0, dy: 10, count: 4) == nil)
    #expect(donut.slice(dx: 0, dy: 200, count: 4) == nil)
    #expect(donut.slice(dx: 0, dy: 100, count: 4) == 0)
    #expect(donut.slice(dx: 100, dy: 0, count: 4) == 1)
    #expect(donut.slice(dx: 0, dy: -100, count: 4) == 2)
    #expect(donut.slice(dx: -100, dy: 0, count: 4) == 3)
    #expect(donut.slice(dx: -5, dy: 100, count: 3) == 0)
}

@Test func redactsSecretsAndKeepsRest() {
    let secrets = ["hunter2!", "s3cr3t value", "abcDEF123456", "sid=zzz999; b=2", "pw0rd", "kim@example.com",
                   "900101-1234567", "010-1234-5678", "4111 1111 1111 1111", "harCookieValue", "AKIAABCDEFGHIJKLMNOP"]
    let input = """
    2026-12-29 10:00:01 INFO orderId=12345 max_tokens: 400
    DB_PASSWORD=hunter2!
    {"api_key": "s3cr3t value", "count": 3}
    curl -H "X: Bearer abcDEF123456"
    Cookie: sid=zzz999; b=2
    postgres://app:pw0rd@db:5432/x
    kim@example.com 900101-1234567 010-1234-5678 4111 1111 1111 1111
    {"name": "Cookie", "value": "harCookieValue"} AKIAABCDEFGHIJKLMNOP
    kim@example.com
    """
    let result = Redactor.redact(input)
    for secret in secrets { #expect(!result.text.contains(secret), "\(secret)") }
    #expect(result.text.contains("2026-12-29 10:00:01 INFO orderId=12345 max_tokens: 400"))
    #expect(result.text.contains("\"count\": 3"))
    #expect(result.text.contains("@db:5432/x"))
    #expect(result.text.components(separatedBy: "[이메일 #1]").count == 3)
}

@Test func redactsPrivateKeyEvenWhenTruncated() {
    #expect(Redactor.redact("a\n-----BEGIN RSA PRIVATE KEY-----\nMIIabc\nxyz").text == "a\n[개인키 #1]")
}

@Test func redactWritesNewFilesOnly() async throws {
    let folder = try tempFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let file = folder.appendingPathComponent("app.log")
    try "token=abc123".write(to: file, atomically: true, encoding: .utf8)
    let action = redactAction
    let first = try await JobRunner.run(action, files: [file], fallback: folder)
    let second = try await JobRunner.run(action, files: [file], fallback: folder)
    #expect(first.files[0].lastPathComponent == "app.가림.log")
    #expect(second.files[0].lastPathComponent == "app.가림 2.log")
    #expect(try String(contentsOf: file, encoding: .utf8) == "token=abc123")
}

@Test func rejectsFoldersAndBinary() async throws {
    let folder = try tempFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let action = redactAction
    await #expect(throws: FileDunkError.self) { try await JobRunner.run(action, files: [folder], fallback: folder) }
    let binary = folder.appendingPathComponent("data")
    try Data([1, 0, 2, 0]).write(to: binary)
    await #expect(throws: FileDunkError.self) { try await JobRunner.run(action, files: [binary], fallback: folder) }
}

@Test func agentsGetReadOnlyFlags() {
    let claude = AgentRunner.claudeArguments(model: nil)
    #expect(claude[claude.firstIndex(of: "--tools")! + 1] == "Read,Glob,Grep")
    #expect(claude.contains("--restricted") && claude.contains("--strict-mcp-config") && !claude.contains("--allowedTools"))
    let agy = AgentRunner.antigravityArguments(model: "m")
    for rule in ["write_file(*)", "command(*)", "read_url(*)", "execute_url(*)", "mcp(*)"] {
        #expect(agy[agy.firstIndex(of: "--settings")! + 1].contains(rule))
    }
    #expect(!agy.contains("--dangerously-skip-permissions") && !agy.contains("--mode"))
}

@Test func parsesAgentOutput() throws {
    #expect(AgentRunner.parseClaude(#"{"type":"assistant","message":{"content":[{"type":"tool_use","name":"Read"}]}}"#) == .tool("Read"))
    #expect(AgentRunner.parseClaude(#"{"type":"result","is_error":false,"result":"끝"}"#) == .result("끝"))
    #expect(AgentRunner.parseClaude(#"{"type":"result","is_error":true,"result":"한도"}"#) == .failure("한도"))
    #expect(AgentRunner.parseClaude("잡음") == nil)
    #expect(AgentRunner.parseAntigravity(#"{"event":"result","result":{"status":"SUCCESS","response":"끝"}}"#) == .result("끝"))
    let denied = AgentRunner.parseAntigravity(#"{"event":"result","result":{"status":"SUCCESS","response":"","denied_actions":[{"action":"read_file"}]}}"#)
    if case .failure = denied {} else { Issue.record("거부된 실행은 실패여야 한다") }
    #expect(try AgentRunner.parseOllama(Data(#"{"message":{"content":"끝"},"done_reason":"stop","prompt_eval_count":10}"#.utf8)) == "끝")
    #expect(throws: FileDunkError.self) { try AgentRunner.parseOllama(Data(#"{"message":{"content":"끝"},"prompt_eval_count":16384}"#.utf8)) }
    #expect(AgentDetector.parseOllamaTags(Data(#"{"models":[{"name":"a:latest"},{"name":"b:cloud"}]}"#.utf8))?.map(\.id) == ["a:latest"])
    #expect(AgentDetector.parseTabbedModels("Fetching...\nm-1\tModel One\n") == [.init("m-1", "Model One")])
}

@Test func antigravityProgressFollowsSteps() {
    let step = { (type: String, state: String) in
        AgentRunner.parseAntigravity(#"{"event":"step_update","step_update":{"step_type":"\#(type)","state":"\#(state)","tool_name":"read_file"}}"#)
    }
    #expect(step("tool", "ACTIVE") == .tool("read_file"))
    #expect(step("tool", "DONE") == .thinking)
    #expect(step("agent_response", "ACTIVE") == .writing)
    #expect(step("agent_response", "DONE") == nil && step("user_input", "DONE") == nil)
}

@Test func readsClaudeModelList() {
    let line = #"{"type":"control_response","response":{"response":{"models":[{"value":"default","resolvedModel":"claude-opus-5-6","supportedEffortLevels":["low","high"]},{"value":"opus","resolvedModel":"claude-opus-5-6","displayName":"Opus 5.6","supportedEffortLevels":["low","high"]},{"value":"claude-haiku-4-5","resolvedModel":"claude-haiku-4-5","displayName":"Haiku 4.5"}]}}}"#
    let found = AgentDetector.parseClaudeModels(line)
    #expect(found?.0.map(\.id) == ["claude-opus-5-6", "claude-haiku-4-5"])
    #expect(found?.0.first?.label == "Opus 5.6")
    #expect(found?.1 == ["low", "high"])
}

@Test func effortFollowsModel() throws {
    let models = AgentDetector.groupVariants([.init("neon-high", "Neon (High)"), .init("neon-low", "Neon (Low)"), .init("orch-neon", "Orchestrator (Neon)")])
    #expect(models.map(\.id) == ["neon", "orch-neon"])
    #expect(models[0].efforts == ["low", "high"])
    var claude = AgentInfo(kind: .claude, status: .ready, models: [.init("big", efforts: ["low", "max"]), .init("old")])
    claude.defaultEfforts = ["low"]
    let list = [claude, AgentInfo(kind: .antigravity, status: .ready, models: models)]
    var settings = FileDunkSettings()
    settings.efforts = ["claude": "max", "antigravity": "low"]
    settings.models = ["claude": "big", "antigravity": "neon"]
    #expect(try AgentChoice.resolve(settings: settings, agents: list).effort == "max")
    settings.models["claude"] = "old"
    #expect(try AgentChoice.resolve(settings: settings, agents: list).effort == nil)
    settings.models["claude"] = nil
    #expect(try AgentChoice.resolve(settings: settings, agents: list).effort == nil)
    settings.defaultAgent = .antigravity
    let choice = try AgentChoice.resolve(settings: settings, agents: list)
    #expect(choice.model == "neon-low" && choice.effort == nil)
}

@Test func unknownFilesAreSniffed() throws {
    let folder = try tempFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let binary = folder.appendingPathComponent("a.weird"), text = folder.appendingPathComponent("b.weird")
    try Data([0x7F, 0x45, 0, 0]).write(to: binary)
    try Data("글자".utf8).write(to: text)
    #expect(FileKind.detect(binary) == .other && FileKind.detect(text) == .text && FileKind.detect(folder) == .other)
    #expect(ActionLibrary.matching([binary], in: ActionLibrary.builtIn).isEmpty)
    #expect(!ActionLibrary.matching([text], in: ActionLibrary.builtIn).isEmpty)
}

@Test func unsupportedExtensionIsRejected() {
    #expect(throws: FileDunkError.self) { try FileDunkAction.parse("---\nname: a\nmatch: .zip\n---\nx", id: "a") }
    #expect(FileKind.of(url("a.xlsx")) == .document && FileKind.of(url("a.hwp")) == .document)
}

@Test func excelDatesAndColumns() {
    #expect(ExcelDate.string(46357, format: "yyyy-mm-dd", from1904: false) == "2026-12-01")
    #expect(ExcelDate.string(46357.5, format: "m/d/yy h:mm", from1904: false) == "2026-12-01 12:00")
    #expect(ExcelDate.string(0.25, format: "h:mm", from1904: false) == "06:00")
    #expect(ExcelDate.string(1.5, format: "[h]:mm", from1904: false) == "36:00")
    #expect(ExcelDate.string(1200, format: "#,##0\"days\"", from1904: false) == nil)
    #expect(ExcelDate.string(1200, format: "General", from1904: false) == nil)
    #expect(Extractor.columnIndex("A1") == 0 && Extractor.columnIndex("AB12") == 27 && Extractor.columnIndex("12") == nil)
}

@Test func brokenHangulFilesFailSafely() {
    var data = Data([0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1])
    #expect(throws: FileDunkError.self) { try HWP.text(data) }
    data.append(Data(repeating: 0x09, count: 4096))
    #expect(throws: FileDunkError.self) { try HWP.text(data) }
    #expect(throws: FileDunkError.self) { try HWP.text(Data("HWP Document File V3.00".utf8)) }
}

@Test func togglesOneFileTypeOnly() throws {
    let loaded = ActionLibrary.builtIn
    var settings = FileDunkSettings()
    settings.customExtensions = ["vue"]
    let type = { (ext: String) in ActionLibrary.FileType(label: ext, ext: ext) }
    let shown = { (settings: FileDunkSettings, id: String) in
        let action = settings.apply(loaded).first { $0.id == id }!
        return Set(ActionLibrary.fileTypes(settings.apply(loaded), adding: settings.customExtensions).filter { $0.shows(action) }.map(\.ext))
    }
    let before = shown(settings, "summary")
    #expect(before.contains("vue"))
    settings.setShown("summary", in: type("vue"), false, loaded: loaded)
    #expect(shown(settings, "summary") == before.subtracting(["vue"]))
    settings.setShown("summary", in: type("vue"), true, loaded: loaded)
    #expect(shown(settings, "summary") == before)
    // 큰 종류를 꺼도 따로 보이는 확장자는 그대로다.
    settings.setShown("summary", in: type("filedunk-any"), false, loaded: loaded)
    #expect(shown(settings, "summary") == before.subtracting(["filedunk-any"]))
    settings.setShown("summary", in: type("docx"), false, loaded: loaded)
    #expect(shown(settings, "summary") == before.subtracting(["filedunk-any", "docx"]))
    // 원래 안 뜨던 지시문을 추가한 확장자에 켠다.
    settings.setShown("review", in: type("vue"), true, loaded: loaded)
    #expect(shown(settings, "review").contains("vue"))
    #expect(ActionLibrary.matching([url("a.vue")], in: settings.apply(loaded)).map(\.id) == ["summary", "review", "redact"])
    // 반영된 모습을 파일로 저장해도 같은 뜻이다.
    for action in settings.apply(loaded) where !action.kinds.isEmpty || !action.extensions.isEmpty {
        #expect(try FileDunkAction.parse(action.source, id: action.id) == action)
    }
}

@Test func cleansExtensions() throws {
    #expect(try ActionLibrary.cleanExtension(" .VUE ") == "vue")
    for bad in ["", ".", "a b", "a,b", "zip", "../x"] { #expect(throws: FileDunkError.self) { try ActionLibrary.cleanExtension(bad) } }
}

/// 한컴 공개 문서의 사용 조건: 화면, 설명서, 소스에 모두 적어야 한다.
@Test func hancomNoticeStaysEverywhere() throws {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    for path in ["README.md", "README.ko.md", "Sources/FileDunkCore/HWP.swift"] {
        #expect(try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8).contains(Notices.hancom), "\(path)")
    }
}

/// 실제 문서로 확인할 때만 쓴다: FILEDUNK_SAMPLES=폴더 ./scripts/test.sh --filter extractSamples
@Test(.enabled(if: ProcessInfo.processInfo.environment["FILEDUNK_SAMPLES"] != nil))
func extractSamples() async throws {
    let folder = URL(fileURLWithPath: ProcessInfo.processInfo.environment["FILEDUNK_SAMPLES"]!)
    for file in try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) where FileKind.of(file) == .document {
        try await Extractor.text(of: file).write(to: file.appendingPathExtension("extracted"), atomically: true, encoding: .utf8)
    }
}

@Test func promisesStayInReadmes() throws {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let korean = try String(contentsOf: root.appendingPathComponent("README.ko.md"), encoding: .utf8)
    let english = try String(contentsOf: root.appendingPathComponent("README.md"), encoding: .utf8)
    #expect(Notices.promises.count == 4)
    for (index, text) in Notices.promises.enumerated() {
        #expect(korean.contains("\n\(index + 1). \(text)\n"), "\(text)")
        #expect(english.contains("\n\(index + 1). \(English.table[text] ?? "?")\n"), "\(text)")
    }
}

private let rootCause = ActionLibrary.builtIn.first { $0.id == "root-cause" }!

@Test func resultLayoutIsChecked() {
    let body = rootCause.sections.map { "## \($0)\n없음" }
    let good = "상태: 유력함\n\n" + body.joined(separator: "\n")
    #expect(ResultFormat.check(good, rootCause) == .init(state: "유력함", issue: nil))
    #expect(ResultFormat.check("**상태: 자료 부족**\n" + body.joined(separator: "\n"), rootCause).state == "자료 부족")
    #expect(ResultFormat.check("상태: 원인 확인됨 / 유력함\n" + body.joined(separator: "\n"), rootCause).issue == "빠진 항목: 상태")
    #expect(ResultFormat.check("상태: 유력함\n" + body.dropFirst().joined(separator: "\n"), rootCause).issue == "빠진 항목: 유력한 원인")
    #expect(ResultFormat.check("상태: 유력함\n" + body.reversed().joined(separator: "\n"), rootCause).issue == "항목 순서가 정해진 것과 다름")
    #expect(ResultFormat.check("상태: 유력함\n```\n" + body.joined(separator: "\n") + "\n```", rootCause).issue != nil)
    let free = ActionLibrary.builtIn.first { $0.id == "translate" }!
    #expect(ResultFormat.check("아무 글", free) == .init(state: nil, issue: nil))
    #expect(ResultFormat.instruction(free).isEmpty)
}

@Test func earlierResultCanBeDroppedAgain() {
    let earlier = url("server.원인 분석.md"), second = url("server.원인 분석 2.md")
    #expect(rootCause.accepts([url("server.log"), earlier, second]))
    #expect(rootCause.previous(in: [url("server.log"), earlier, second]) == [earlier, second])
    // 결과만 놓거나 관계없는 md를 섞으면 뜨지 않는다.
    #expect(!rootCause.accepts([earlier]))
    #expect(!rootCause.accepts([url("server.log"), url("memo.md")]))
    #expect(AgentRunner.request(rootCause, files: ["server.log", "server.원인 분석.md"]).contains("이전 결과다: server.원인 분석.md"))
    #expect(!AgentRunner.request(rootCause, files: ["server.log"]).contains("이전 결과"))
    let compare = ActionLibrary.builtIn.first { $0.id == "compare" }!
    #expect(compare.previous(in: [url("a.txt"), url("a.비교.md")]).isEmpty)
}

/// 가짜 에이전트로 결과 이름, 판정을 끝까지 확인한다.
@Test func earlierResultEndToEnd() async throws {
    let folder = try tempFolder().appendingPathComponent("새 폴더")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder.deletingLastPathComponent()) }
    let log = folder.appendingPathComponent("server.log"), earlier = folder.appendingPathComponent("server.원인 분석.md")
    try "error".write(to: log, atomically: true, encoding: .utf8)
    try "이전".write(to: earlier, atomically: true, encoding: .utf8)
    let fake = folder.appendingPathComponent("claude")
    let answer = "상태: 자료 부족\n" + rootCause.sections.map { "## \($0)\n없음" }.joined(separator: "\n")
    let line = String(decoding: try JSONSerialization.data(withJSONObject: ["type": "result", "result": answer]), as: UTF8.self)
    try "#!/bin/sh\ncat >/dev/null\ncat <<'END'\n\(line)\nEND\n".write(to: fake, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fake.path)
    let choice = AgentChoice(agent: AgentInfo(kind: .claude, status: .ready, path: fake.path), model: "m", effort: "high")
    // 이전 결과를 먼저 집어도 이름은 자료를 따른다.
    let result = try await JobRunner.run(rootCause, files: [earlier, log], choice: choice, fallback: folder)
    #expect(result.files.map(\.lastPathComponent) == ["server.원인 분석 2.md"])
    #expect(result.issue == nil && result.note.hasPrefix("자료 부족"))
    #expect(try String(contentsOf: earlier, encoding: .utf8) == "이전")

}

@Test func perFileOption() throws {
    #expect(ActionLibrary.builtIn.filter(\.perFile).map(\.id) == ["translate", "extract-text"])
    #expect(try FileDunkAction.parse("---\nname: a\nmatch: pdf\nper-file: yes\nmin-files: 2\n---\nx", id: "a").perFile == false)
}

@Test func eachFileKeepsGoingAfterFailure() async throws {
    let files = (0..<5).map { url("\($0).txt") }
    let work: @Sendable (URL) async throws -> JobResult = { file in
        if file.lastPathComponent == "1.txt" { throw FileDunkError("고장") }
        return JobResult(files: [file], note: "")
    }
    let result = try await JobRunner.eachFile(files, progress: { _ in }, work)
    #expect(result.files.map(\.lastPathComponent) == ["0.txt", "2.txt", "3.txt", "4.txt"])
    #expect(result.note == "결과 4개 완료, 1개 실패 (1.txt: 고장)")
    let clean = try await JobRunner.eachFile(files, progress: { _ in }) { JobResult(files: [$0], note: "") }
    #expect(clean.note == "결과 5개 완료")
    await #expect(throws: FileDunkError.self) { try await JobRunner.eachFile(files, progress: { _ in }) { _ in throw FileDunkError("전부") } }
    let task = Task { try await JobRunner.eachFile(files, progress: { _ in }) { file in
        try await Task.sleep(nanoseconds: 5_000_000_000)
        return JobResult(files: [file], note: "")
    } }
    task.cancel()
    await #expect(throws: (any Error).self) { try await task.value }
}

/// 언어는 모든 시험이 함께 쓰는 값이라, 바꾸지 않고 표만 확인한다.
@Test func everyPhraseHasEnglish() throws {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Sources")
    let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)!.compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
    let table = try String(contentsOf: root.appendingPathComponent("FileDunkCore/English.swift"), encoding: .utf8)
    // 작업 정의와 규칙은 언어별로 통째로 따로 있다. 가리기 이름은 아래에서 따로 본다.
    let skipped = ["English.swift", "Localization.swift"]
    var count = 0
    for file in files where !skipped.contains(file.lastPathComponent) {
        let source = Array(try String(contentsOf: file, encoding: .utf8))
        for (literal, wrapped) in literals(source) where literal.unicodeScalars.contains(where: { (0xAC00...0xD7A3).contains($0.value) }) {
            if literal == Notices.hancom || file.lastPathComponent == "Redactor.swift" && !wrapped {
                #expect(literal == Notices.hancom || table.contains("\"\(literal)\": \""), "\(literal)")
                continue
            }
            #expect(wrapped, "L()로 감싸지 않음: \(file.lastPathComponent) \(literal)")
            #expect(table.contains("\"\(literal)\": \""), "영어 없음: \(literal)")
            count += 1
        }
    }
    #expect(count > 150)
    for (korean, english) in English.table {
        #expect(!english.unicodeScalars.contains { (0xAC00...0xD7A3).contains($0.value) }, "\(english)")
        #expect(korean.components(separatedBy: "{").count == english.components(separatedBy: "{").count, "\(korean)")
    }
    #expect(Set(English.actions.keys) == Set(ActionLibrary.builtInSources.map(\.0)))
}

/// 주석과 여러 줄 문자열을 뺀 문자열들. 값이 들어가는 자리는 {} 로 바꾼다.
private func literals(_ s: [Character]) -> [(String, Bool)] {
    var found: [(String, Bool)] = [], i = 0
    func starts(_ text: String, _ at: Int) -> Bool { at + text.count <= s.count && String(s[at..<(at + text.count)]) == text }
    func read(_ start: Int) -> (String, Int) {
        var i = start + 1, text = ""
        while s[i] != "\"" {
            if s[i] == "\\", s[i + 1] == "(" {
                var depth = 1
                i += 2
                while depth > 0 {
                    if s[i] == "\"" {
                        let inner = read(i)
                        found.append((inner.0, i >= 2 && starts("L(", i - 2)))
                        i = inner.1
                        continue
                    }
                    depth += s[i] == "(" ? 1 : s[i] == ")" ? -1 : 0
                    i += 1
                }
                text += "{}"
            } else if s[i] == "\\" { text += String(s[i...(i + 1)]); i += 2 } else { text.append(s[i]); i += 1 }
        }
        return (text, i + 1)
    }
    while i < s.count {
        if starts("//", i) { while i < s.count, s[i] != "\n" { i += 1 }; continue }
        if starts("\"\"\"", i) { i += 3; while !starts("\"\"\"", i) { i += 1 }; i += 3; continue }
        if starts("#\"", i) { i += 2; while !starts("\"#", i) { i += 1 }; i += 2; continue }
        if s[i] == "\"" {
            let (text, next) = read(i)
            found.append((text, i >= 2 && starts("L(", i - 2)))
            i = next
            continue
        }
        i += 1
    }
    return found
}

@Test func picksLanguage() {
    #expect(Localizer.resolve(nil, preferred: ["ko-KR"]) == .korean)
    #expect(Localizer.resolve(nil, preferred: ["ja-JP"]) == .english)
    #expect(Localizer.resolve(.korean, preferred: ["en-US"]) == .korean)
    #expect(L("\("a{}b") 외 \(3)개") == "a{}b 외 3개")
}
