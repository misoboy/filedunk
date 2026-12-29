import Foundation
import Testing
@testable import FileDunkCore

// 진짜 에이전트를 부르지 않고, 같은 말을 하는 가짜 프로그램으로 확인한다.

private func withFolder(_ body: (URL) async throws -> Void) async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("filedunk-agent-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    try await body(folder)
}

private func program(_ folder: URL, _ name: String, _ script: String) throws -> String {
    let file = folder.appendingPathComponent(name)
    try ("#!/bin/sh\n" + script + "\n").write(to: file, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
    return file.path
}

private func choice(_ kind: AgentKind, _ path: String?, model: String? = nil) -> AgentChoice {
    AgentChoice(agent: AgentInfo(kind: kind, status: .ready, path: path), model: model, effort: nil)
}
private let summary = PlainAction.make()
private enum PlainAction {
    static func make(perFile: Bool = false) -> FileDunkAction {
        var action = FileDunkAction(id: "t", name: "정리", kinds: [.text], prompt: "정리해 줘")
        action.perFile = perFile
        return action
    }
}

@Test func detectsInstalledAgents() async throws {
    try await withFolder { folder in
        _ = try program(folder, "claude", #"""
        case "$*" in
          --version) echo "9.9.9 (Claude Code)";;
          "auth status") echo '{"loggedIn": true}';;
          *) read -r line; echo '{"type":"system"}'
             echo '{"type":"control_response","response":{"response":{"models":[{"value":"default","supportedEffortLevels":["low","high"]},{"value":"sonnet","resolvedModel":"claude-sonnet-x","displayName":"Sonnet X","supportedEffortLevels":["low"]}]}}}';;
        esac
        """#)
        _ = try program(folder, "agy", #"""
        case "$*" in
          --version) echo "1.2.3";;
          "login --status") exit 0;;
          models) printf 'neon-low\tNeon (Low)\nneon-high\tNeon (High)\nplain\tPlain\n';;
        esac
        """#)
        _ = try program(folder, "grok", #"[ "$1" = models ] && echo "Not authenticated"; exit 1"#)
        _ = try program(folder, "codex", "echo codex 1")
        let found = await AgentDetector(searchPaths: [folder.path]).detectAll()
        #expect(found.map(\.kind) == AgentKind.allCases)
        let claude = try #require(found.first { $0.kind == .claude })
        #expect(claude.status == .ready && claude.version == "9.9.9 (Claude Code)")
        #expect(claude.models == [.init("claude-sonnet-x", "Sonnet X", efforts: ["low"])] && claude.defaultEfforts == ["low", "high"])
        let agy = try #require(found.first { $0.kind == .antigravity })
        #expect(agy.status == .ready && agy.models.map(\.id) == ["neon", "plain"] && agy.models[0].efforts == ["low", "high"])
        #expect(found.first { $0.kind == .grok }?.status == .needsLogin)
        #expect(found.first { $0.kind == .codex }?.status == .unsupported)
        #expect(found.first { $0.kind == .gemini }?.status == .notInstalled)
        // 로그인하지 않았으면 쓸 수 없다고 알린다.
        _ = try program(folder, "claude", #"[ "$1" = auth ] && echo '{"loggedIn": false}'"#)
        _ = try program(folder, "agy", "exit 1")
        let detector = AgentDetector(searchPaths: [folder.path])
        #expect(await detector.detect(.claude).status == .needsLogin)
        #expect(await detector.detect(.antigravity).status == .needsLogin)
    }
}

@Test func antigravityRunLeavesNoConversation() async throws {
    try await withFolder { folder in
        let id = UUID().uuidString.lowercased(), log = folder.appendingPathComponent("calls").path
        let path = try program(folder, "agy", """
        echo "$*" >> '\(log)'
        [ "$1" = conversations ] && exit 0
        cat > '\(folder.path)/prompt'
        echo '{"event":"init","conversation_id":"\(id)"}'
        echo '{"event":"step_update","step_update":{"step_type":"tool","state":"ACTIVE","tool_name":"read_file"}}'
        echo '{"event":"step_update","step_update":{"step_type":"agent_response","state":"ACTIVE"}}'
        echo '{"event":"result","result":{"status":"SUCCESS","response":"정리한 글"}}'
        """)
        let file = folder.appendingPathComponent("a.txt")
        try "원본".write(to: file, atomically: true, encoding: .utf8)
        let result = try await JobRunner.run(summary, files: [file], choice: choice(.antigravity, path, model: "neon"), fallback: folder)
        #expect(result.files.map(\.lastPathComponent) == ["a.정리.md"])
        #expect(try String(contentsOf: result.files[0], encoding: .utf8) == "정리한 글\n")
        let calls = try String(contentsOfFile: log, encoding: .utf8)
        #expect(calls.contains("--model neon") && calls.contains("conversations clean --yes \(id)"))
        #expect(try String(contentsOf: folder.appendingPathComponent("prompt"), encoding: .utf8).contains("정리해 줘"))
        // 실패해도 대화는 지운다.
        let failing = try program(folder, "agy2", """
        echo "$*" >> '\(log)2'
        [ "$1" = conversations ] && exit 0
        echo '{"event":"init","conversation_id":"\(id)"}'
        echo '{"event":"result","result":{"status":"ERROR","error":"한도 초과"}}'
        """)
        await #expect(throws: FileDunkError("한도 초과")) {
            try await JobRunner.run(summary, files: [file], choice: choice(.antigravity, failing), fallback: folder)
        }
        #expect(try String(contentsOfFile: log + "2", encoding: .utf8).contains("conversations clean"))
    }
}

@Test func agentFailuresLeaveNoResult() async throws {
    try await withFolder { folder in
        let file = folder.appendingPathComponent("a.txt")
        try "원본".write(to: file, atomically: true, encoding: .utf8)
        func attempt(_ choice: AgentChoice?) async -> String {
            do { _ = try await JobRunner.run(summary, files: [file], choice: choice, fallback: folder); return "성공" } catch { return error.localizedDescription }
        }
        #expect(await attempt(nil) == "쓸 수 있는 에이전트가 없습니다")
        #expect(await attempt(choice(.claude, nil)) == "Claude 실행 파일을 찾지 못했습니다")
        #expect(await attempt(choice(.grok, "/bin/echo")) == "Grok는 아직 지원하지 않습니다")
        #expect(await attempt(choice(.claude, try program(folder, "c1", "echo 고장 >&2; exit 3"))) == "고장")
        #expect(await attempt(choice(.claude, try program(folder, "c2", "exit 4"))) == "프로세스가 코드 4로 끝났습니다")
        #expect(await attempt(choice(.claude, try program(folder, "c3", "cat >/dev/null"))) == "결과를 받지 못했습니다")
        #expect(await attempt(choice(.claude, try program(folder, "c4", #"echo '{"type":"result","is_error":true,"result":"로그인 만료"}'"#))) == "로그인 만료")
        #expect(await attempt(choice(.ollama, nil)) == "Ollama에 받아 둔 모델이 없습니다")
        // 로컬 모델에 너무 큰 파일은 보내기 전에 멈춘다.
        try String(repeating: "가", count: 20_000).write(to: file, atomically: true, encoding: .utf8)
        #expect(await attempt(choice(.ollama, nil, model: "m")) == "로컬 모델에는 파일이 너무 큽니다 (최대 30KB)")
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.hasSuffix(".md") }.isEmpty)
    }
}

@Test func perFileJobsAndReadOnlyFolders() async throws {
    try await withFolder { folder in
        let path = try program(folder, "claude", #"cat >/dev/null; echo '{"type":"assistant","message":{"content":[{"type":"tool_use","name":"Read"}]}}'; echo '{"type":"result","result":"끝"}'"#)
        let locked = folder.appendingPathComponent("읽기 전용"), fallback = folder.appendingPathComponent("results")
        try FileManager.default.createDirectory(at: locked, withIntermediateDirectories: true)
        let files = ["a.txt", "b.txt", "c.txt"].map { locked.appendingPathComponent($0) }
        for file in files { try "글".write(to: file, atomically: true, encoding: .utf8) }
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: locked.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path) }
        let result = try await JobRunner.run(PlainAction.make(perFile: true), files: files, choice: choice(.claude, path), fallback: fallback)
        #expect(result.files.map { $0.deletingLastPathComponent().lastPathComponent } == ["results", "results", "results"])
        #expect(result.files.map(\.lastPathComponent) == ["a.정리.md", "b.정리.md", "c.정리.md"])
        #expect(try FileManager.default.contentsOfDirectory(atPath: locked.path).count == 3)
    }
}

@Test func processesStopOnTimeoutAndCancel() async throws {
    let sleep = URL(fileURLWithPath: "/bin/sleep")
    #expect(await ProcessRunner.capture(executable: sleep, arguments: ["30"], timeout: 0.3) == nil)
    #expect(await ProcessRunner.capture(executable: URL(fileURLWithPath: "/no/such"), arguments: []) == nil)
    await #expect(throws: (any Error).self) { for try await _ in ProcessRunner.lines(executable: URL(fileURLWithPath: "/no/such"), arguments: []) {} }
    let started = Date()
    let task = Task { for try await _ in ProcessRunner.lines(executable: sleep, arguments: ["30"]) {} }
    try await Task.sleep(nanoseconds: 200_000_000)
    task.cancel()
    _ = await task.result
    #expect(Date().timeIntervalSince(started) < 10)
    let env = ProcessRunner.childEnvironment(path: "/x")
    #expect(env["PATH"] == "/x" && env["CLAUDECODE"] == nil)
}

@Test func everyStateHasWords() {
    for kind in AgentKind.allCases { #expect(!kind.label.isEmpty && !kind.note.isEmpty) }
    for status in [AgentInfo.Status.ready, .needsLogin, .serverDown, .unsupported, .notInstalled] {
        #expect(!AgentInfo(kind: .claude, status: status).statusLabel.isEmpty)
    }
    #expect(AgentInfo.effortOrder.allSatisfy { AgentInfo.effortLabel($0) != $0 } && AgentInfo.effortLabel("새것") == "새것")
    #expect(Notices.dataFlow.count == 4 && ![Notices.license, Notices.warranty, Notices.affiliation].contains(""))
}

/// 끝나는 순간의 마지막 출력을 잃어버린 적이 있다. 여러 개를 동시에 여러 번 돌려 확인한다.
@Test func outputIsNeverCutShort() async {
    let shell = URL(fileURLWithPath: "/bin/sh")
    var lost = 0
    for _ in 0..<40 {
        lost += await withTaskGroup(of: Int.self) { group in
            for _ in 0..<16 {
                group.addTask {
                    let out = await ProcessRunner.capture(executable: shell, arguments: ["-c", "printf 0123456789; printf 고장 >&2"], timeout: 30)
                    return out?.stdout == "0123456789" && out?.stderr == "고장" ? 0 : 1
                }
            }
            for _ in 0..<4 {
                group.addTask {
                    do {
                        for try await _ in ProcessRunner.lines(executable: shell, arguments: ["-c", "printf 고장 >&2; exit 3"]) {}
                        return 1
                    } catch { return error.localizedDescription == "고장" ? 0 : 1 }
                }
            }
            return await group.reduce(0, +)
        }
    }
    #expect(lost == 0)
}

/// 뒤에 남은 자식이 출력을 붙잡고 있어도 시간 안에 돌아온다.
@Test func leftoverChildDoesNotHang() async {
    let started = Date()
    _ = await ProcessRunner.capture(executable: URL(fileURLWithPath: "/bin/sh"), arguments: ["-c", "sleep 20 & echo hi"], timeout: 1)
    #expect(Date().timeIntervalSince(started) < 8)
}

/// 입력을 다 읽기 전에 끝나는 프로그램에 써도 앱이 꺼지지 않는다. (SIGPIPE)
@Test func earlyExitWhileWritingDoesNotCrash() async {
    let prompt = String(repeating: "가나다라", count: 100_000)
    for _ in 0..<20 {
        do {
            for try await _ in ProcessRunner.lines(executable: URL(fileURLWithPath: "/bin/sh"),
                                                   arguments: ["-c", "printf 고장 >&2; exit 3"], stdin: prompt) {}
            Issue.record("오류가 나야 한다")
        } catch { #expect(error.localizedDescription == "고장") }
    }
}
