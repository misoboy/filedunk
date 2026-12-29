import Foundation

public struct JobResult: Sendable {
    public var files: [URL]
    public var note: String
    /// 정해진 구성과 다른 점. 결과는 그대로 저장한다.
    public var issue: String? = nil
}

public enum JobRunner {
    static let agentLimit = 50 * 1024 * 1024
    static let redactLimit = 100 * 1024 * 1024

    /// 원본은 건드리지 않는다. 결과는 원본 옆에, 못 쓰면 fallback 폴더에 새 파일로 만든다.
    public static func run(_ action: FileDunkAction, files: [URL], choice: AgentChoice? = nil, fallback: URL, timeout: TimeInterval = 600,
                           progress: @escaping @Sendable (String) -> Void = { _ in }) async throws -> JobResult {
        guard action.perFile, action.engine == .agent, files.count > 1 else {
            return try await runOnce(action, files: files, choice: choice, fallback: fallback, timeout: timeout, progress: progress)
        }
        return try await eachFile(files, progress: progress) { file in
            try await runOnce(action, files: [file], choice: choice, fallback: fallback, timeout: timeout, progress: { _ in })
        }
    }

    /// 두 개씩 돌린다. 하나가 실패해도 나머지는 계속하고, 모두 실패했을 때만 실패로 본다.
    static func eachFile(_ files: [URL], progress: @escaping @Sendable (String) -> Void,
                         _ work: @escaping @Sendable (URL) async throws -> JobResult) async throws -> JobResult {
        let outcomes = Outcomes(count: files.count)
        progress(L("\(files.count)개 중 \(0)개 끝남"))
        // 일꾼 둘이 다음 파일을 하나씩 가져간다. 순번과 결과를 한곳에 두어 최적화 빌드에서도 섞이지 않게 한다.
        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<min(2, files.count) {
                group.addTask {
                    while !Task.isCancelled, let index = await outcomes.take() {
                        do { await outcomes.finish(index, .success(try await work(files[index]))) }
                        catch { await outcomes.finish(index, .failure(error)) }
                        progress(L("\(files.count)개 중 \(await outcomes.finished)개 끝남"))
                    }
                }
            }
        }
        try Task.checkCancellation()
        var made: [URL] = []
        var odd = 0
        var failures: [(Int, Error)] = []
        for (index, outcome) in await outcomes.all.enumerated() {
            switch outcome {
            case .success(let result):
                made += result.files
                if result.issue != nil { odd += 1 }
            case .failure(let error): failures.append((index, error))
            case nil: break
            }
        }
        let issue = odd > 0 ? L("구성이 다른 결과 \(odd)개") : nil
        guard let (index, error) = failures.first else {
            return JobResult(files: made, note: L("결과 \(made.count)개 완료"), issue: issue)
        }
        if made.isEmpty { throw error }
        let name = files[index].lastPathComponent
        return JobResult(files: made, note: L("결과 \(made.count)개 완료, \(failures.count)개 실패 (\(name): \(error.localizedDescription))"), issue: issue)
    }

    private static func runOnce(_ action: FileDunkAction, files: [URL], choice: AgentChoice?, fallback: URL, timeout: TimeInterval,
                                progress: @escaping @Sendable (String) -> Void) async throws -> JobResult {
        try validate(files, limit: action.engine == .agent ? agentLimit : redactLimit)
        switch action.engine {
        case .redact: return try redact(files, fallback: fallback)
        case .agent:
            guard let choice else { throw FileDunkError(L("쓸 수 있는 에이전트가 없습니다")) }
            if let bad = files.first(where: { FileKind.detect($0) == .other || (FileKind.of($0) == .text && FileKind.looksBinary($0)) }) {
                throw FileDunkError(L("\(bad.lastPathComponent)은 글자로 된 파일이 아닙니다"))
            }
            guard files.allSatisfy({ choice.agent.kind.inputs.contains(FileKind.detect($0)) }) else {
                throw FileDunkError(L("\(choice.agent.kind.label)는 이 파일 종류를 읽지 못합니다. 다른 에이전트를 골라 주세요"))
            }
            return try await withThrowingTaskGroup(of: JobResult.self) { group in
                group.addTask { try await agent(action, files: files, choice: choice, fallback: fallback, progress: progress) }
                group.addTask {
                    try await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
                    throw FileDunkError(L("\(Int(timeout / 60))분 안에 끝나지 않아 멈췄습니다"))
                }
                defer { group.cancelAll() }
                return try await group.next()!
            }
        }
    }

    static func validate(_ files: [URL], limit: Int) throws {
        guard !files.isEmpty else { throw FileDunkError(L("파일이 없습니다")) }
        var total = 0
        for file in files {
            let values = try file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            guard values.isRegularFile == true else { throw FileDunkError(L("폴더나 링크는 아직 처리하지 못합니다")) }
            total += values.fileSize ?? 0
        }
        if total > limit { throw FileDunkError(L("파일이 너무 큽니다 (최대 \(limit / 1024 / 1024)MB)")) }
    }

    static func agent(_ action: FileDunkAction, files dropped: [URL], choice: AgentChoice, fallback: URL,
                      progress: @escaping @Sendable (String) -> Void) async throws -> JobResult {
        // 결과 이름과 위치는 이전 결과가 아니라 자료를 따른다.
        let earlier = action.previous(in: dropped)
        let sources = dropped.filter { !earlier.contains($0) }
        let files = sources + earlier
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("filedunk-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: folder) }
        var names: [String] = []
        for file in files {
            if FileKind.of(file) == .document {
                let target = freeURL(folder, name: file.lastPathComponent + ".txt")
                progress(L("문서에서 글자 뽑는 중"))
                try Data(try await Extractor.text(of: file).utf8).write(to: target)
                names.append(target.lastPathComponent)
            } else {
                let target = freeURL(folder, name: file.lastPathComponent)
                try FileManager.default.copyItem(at: file, to: target)
                names.append(target.lastPathComponent)
            }
        }
        progress(L("생각하는 중"))
        let text = try await AgentRunner.run(action, choice: choice, folder: folder, files: names, progress: progress)
        let stem = files[0].deletingPathExtension().lastPathComponent
        let extra = sources.count > 1 ? L(" 외 \(sources.count - 1)개") : ""
        let check = ResultFormat.check(text, action)
        let url = try write(Data((text + "\n").utf8), name: "\(stem)\(extra).\(action.name).md",
                            beside: files[0], fallback: fallback)
        var note = check.state ?? L("완료")
        if let state = check.state, state == action.states.last {
            note = L("\(state). 부족한 자료를 원본, 이 결과와 함께 다시 놓으면 이어서 봐요")
        }
        return JobResult(files: [url], note: note, issue: check.issue)
    }

    static func redact(_ files: [URL], fallback: URL) throws -> JobResult {
        // 하나라도 못 읽으면 아무것도 쓰지 않는다.
        let results = try files.map { ($0, Redactor.redact(try Redactor.decode(Data(contentsOf: $0)))) }
        var counts: [String: Int] = [:]
        var urls: [URL] = []
        for (file, result) in results {
            counts.merge(result.counts, uniquingKeysWith: +)
            let ext = file.pathExtension
            let name = file.deletingPathExtension().lastPathComponent + L(".가림") + (ext.isEmpty ? "" : ".\(ext)")
            urls.append(try write(Data(result.text.utf8), name: name, beside: file, fallback: fallback))
        }
        let detail = counts.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", ")
        return JobResult(files: urls, note: detail.isEmpty ? L("찾은 비밀값 없음, 직접 확인 필요") : L("\(detail) 가림, 공유 전 확인 필요"))
    }

    static func write(_ data: Data, name: String, beside file: URL, fallback: URL) throws -> URL {
        let safe = name.replacingOccurrences(of: "/", with: "-")
        let near = freeURL(file.deletingLastPathComponent(), name: safe)
        do {
            try data.write(to: near, options: .withoutOverwriting)
            return near
        } catch {
            try FileManager.default.createDirectory(at: fallback, withIntermediateDirectories: true)
            let other = freeURL(fallback, name: safe)
            try data.write(to: other, options: .withoutOverwriting)
            return other
        }
    }

    static func freeURL(_ folder: URL, name: String) -> URL {
        let ext = (name as NSString).pathExtension
        let stem = (name as NSString).deletingPathExtension
        var url = folder.appendingPathComponent(name)
        var number = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = folder.appendingPathComponent(ext.isEmpty ? "\(stem) \(number)" : "\(stem) \(number).\(ext)")
            number += 1
        }
        return url
    }
}

private actor Outcomes {
    private(set) var all: [Result<JobResult, Error>?]
    private var next = 0
    var finished: Int { all.filter { $0 != nil }.count }

    init(count: Int) { all = Array(repeating: nil, count: count) }

    func take() -> Int? {
        guard next < all.count else { return nil }
        defer { next += 1 }
        return next
    }

    func finish(_ index: Int, _ outcome: Result<JobResult, Error>) { all[index] = outcome }
}
