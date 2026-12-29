import Compression
import Foundation

// 본 제품은 한글과컴퓨터의 한/글 문서 파일(.hwp) 공개 문서를 참고하여 개발하였습니다.
// 위 문장은 한컴 공개 문서의 사용 조건이다. 앱의 정보 화면과 README에도 같은 문장이 있어야 하며 지우면 안 된다.

/// 한글 5.0 이후의 .hwp에서 본문 글자를 뽑는다. 겉은 OLE 복합 문서, 안은 압축된 레코드 묶음이다.
enum HWP {
    static func text(_ data: Data) throws -> String {
        if data.starts(with: Array("HWP Document File".utf8)) {
            throw FileDunkError(L("한글 97 이전 형식은 읽지 못합니다. 한글에서 다시 저장해 주세요"))
        }
        let file = try CompoundFile(data)
        guard let header = try file.stream("FileHeader"), header.count >= 40,
              header.starts(with: Array("HWP Document File".utf8)) else { throw FileDunkError(L("한글 문서가 아닙니다")) }
        let flags = header[36]
        if flags & 0b10 != 0 { throw FileDunkError(L("암호가 걸린 한글 문서입니다")) }
        if flags & 0b100 != 0 { throw FileDunkError(L("배포용으로 잠근 한글 문서는 읽지 못합니다")) }

        var output = ""
        var index = 0
        var budget = Extractor.sizeLimit
        while let raw = try file.stream("Section\(index)") {
            let body = flags & 1 != 0 ? try inflate(raw, limit: budget) : raw
            budget -= body.count
            output += section(body) + "\n"
            index += 1
        }
        guard index > 0 else { throw FileDunkError(L("한글 문서의 본문을 찾지 못했습니다")) }
        return output
    }

    /// 레코드를 차례로 훑는다. 표는 행마다 한 줄에 칸을 | 로 나눠 적는다.
    static func section(_ bytes: [UInt8]) -> String {
        var output = ""
        var tables: [(level: Int, row: Int)] = []
        var position = 0
        while position + 4 <= bytes.count {
            let header = bytes.u32(position)
            position += 4
            let tag = header & 0x3FF
            let level = header >> 10 & 0x3FF
            var size = header >> 20
            if size == 0xFFF {
                guard position + 4 <= bytes.count else { break }
                size = bytes.u32(position)
                position += 4
            }
            guard size <= bytes.count - position else { break }
            while let table = tables.last, level < table.level {
                tables.removeLast()
                output += tables.isEmpty ? "|\n" : "| "
            }
            switch tag {
            case 77: tables.append((level, -1))  // 표
            case 72 where tables.last?.level == level && size >= 12:  // 표의 칸
                let row = bytes.u16(position + 10)
                if tables[tables.count - 1].row >= 0 { output += "| " }
                if tables[tables.count - 1].row != row && tables[tables.count - 1].row >= 0 && tables.count == 1 { output += "\n" }
                tables[tables.count - 1].row = row
            case 67:  // 문단 글자
                let line = paragraph(bytes, position, size).trimmingCharacters(in: .whitespacesAndNewlines)
                if !line.isEmpty { output += tables.isEmpty ? line + "\n" : line.replacingOccurrences(of: "\n", with: " ") + " " }
            default: break
            }
            position += size
        }
        if !tables.isEmpty { output += "|\n" }
        return output
    }

    private static func paragraph(_ bytes: [UInt8], _ start: Int, _ size: Int) -> String {
        var units: [UInt16] = []
        var index = start
        let end = start + size / 2 * 2
        while index < end {
            let unit = UInt16(bytes.u16(index))
            switch unit {
            case 9: units.append(9); index += 16
            case 10, 13: units.append(10); index += 2
            case 24: units.append(45); index += 2
            case 30, 31: units.append(32); index += 2
            case 0, 25...29: index += 2
            case 1...23: index += 16  // 표, 그림, 각주 등이 있던 자리
            default: units.append(unit); index += 2
            }
        }
        return String(decoding: units, as: UTF16.self)
    }

    /// 머리글 없는 deflate를 푼다. 풀린 크기가 한도를 넘으면 멈춘다.
    static func inflate(_ input: [UInt8], limit: Int) throws -> [UInt8] {
        let failure = FileDunkError(L("한글 문서의 압축을 풀지 못했습니다"))
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: 65536)
        defer { buffer.deallocate() }
        return try input.withUnsafeBufferPointer { source in
            guard let base = source.baseAddress else { throw failure }
            var stream = compression_stream(dst_ptr: buffer, dst_size: 65536, src_ptr: base, src_size: source.count, state: nil)
            guard compression_stream_init(&stream, COMPRESSION_STREAM_DECODE, COMPRESSION_ZLIB) == COMPRESSION_STATUS_OK else { throw failure }
            defer { compression_stream_destroy(&stream) }
            stream.src_ptr = base
            stream.src_size = source.count
            var output: [UInt8] = []
            while true {
                stream.dst_ptr = buffer
                stream.dst_size = 65536
                let status = compression_stream_process(&stream, Int32(COMPRESSION_STREAM_FINALIZE.rawValue))
                let written = 65536 - stream.dst_size
                output.append(contentsOf: UnsafeBufferPointer(start: buffer, count: written))
                if output.count > limit { throw FileDunkError(L("압축을 풀면 너무 큽니다")) }
                if status == COMPRESSION_STATUS_END { return output }
                guard status == COMPRESSION_STATUS_OK, written > 0 else { throw failure }
            }
        }
    }
}

/// OLE 복합 문서에서 이름으로 스트림을 꺼낸다. 손상된 파일에서도 범위를 벗어나거나 끝없이 돌지 않는다.
struct CompoundFile {
    private let bytes: [UInt8]
    private let sectorSize: Int
    private let miniCutoff: Int
    private var fat: [Int] = []
    private var miniFat: [Int] = []
    private var miniStream: [UInt8] = []
    private var entries: [String: (start: Int, size: Int)] = [:]
    private static var broken: FileDunkError { FileDunkError(L("손상된 문서입니다")) }

    init(_ data: Data) throws {
        bytes = [UInt8](data)
        guard bytes.count >= 512, bytes.starts(with: [0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1]) else {
            throw FileDunkError(L("한글 문서가 아닙니다"))
        }
        let shift = bytes.u16(30)
        guard shift == 9 || shift == 12 else { throw Self.broken }
        sectorSize = 1 << shift
        miniCutoff = bytes.u32(56)

        var fatSectors = (0..<109).map { bytes.u32(76 + $0 * 4) }
        var next = bytes.u32(68)
        var visited = Set<Int>()
        while next < 0xFFFF_FFFA {
            guard visited.insert(next).inserted, let base = offset(next) else { throw Self.broken }
            fatSectors += (0..<(sectorSize / 4 - 1)).map { bytes.u32(base + $0 * 4) }
            next = bytes.u32(base + sectorSize - 4)
        }
        for sector in fatSectors where sector < 0xFFFF_FFFA {
            guard let base = offset(sector) else { throw Self.broken }
            fat += (0..<(sectorSize / 4)).map { bytes.u32(base + $0 * 4) }
        }
        let mini = try chain(bytes.u32(60))
        miniFat = (0..<(mini.count / 4)).map { mini.u32($0 * 4) }

        let directory = try chain(bytes.u32(48))
        for base in stride(from: 0, to: directory.count - 127, by: 128) {
            let type = directory[base + 66]
            let length = directory.u16(base + 64)
            guard type == 2 || type == 5, length >= 2, length <= 64 else { continue }
            let units = (0..<(length / 2 - 1)).map { UInt16(directory.u16(base + $0 * 2)) }
            let entry = (start: directory.u32(base + 116), size: directory.u32(base + 120))
            if type == 5 { miniStream = try chain(entry.start) } else { entries[String(decoding: units, as: UTF16.self)] = entry }
        }
    }

    func stream(_ name: String) throws -> [UInt8]? {
        guard let entry = entries[name] else { return nil }
        if entry.size == 0 { return [] }
        var data: [UInt8] = []
        if entry.size >= miniCutoff { data = try chain(entry.start) } else {
            var sector = entry.start
            var visited = Set<Int>()
            while sector < 0xFFFF_FFFA {
                guard visited.insert(sector).inserted, sector < miniFat.count, sector * 64 < miniStream.count else { throw Self.broken }
                data += miniStream[(sector * 64)..<min(sector * 64 + 64, miniStream.count)]
                sector = miniFat[sector]
            }
        }
        guard data.count >= entry.size else { throw Self.broken }
        return Array(data[0..<entry.size])
    }

    private func offset(_ sector: Int) -> Int? {
        let base = (sector + 1) * sectorSize
        return base + sectorSize <= bytes.count ? base : nil
    }

    private func chain(_ start: Int) throws -> [UInt8] {
        var output: [UInt8] = []
        var sector = start
        var visited = Set<Int>()
        while sector < 0xFFFF_FFFA {
            guard visited.insert(sector).inserted, sector < fat.count else { throw Self.broken }
            // 마지막 구역은 짧게 끝날 수 있다.
            let base = (sector + 1) * sectorSize
            guard base < bytes.count else { throw Self.broken }
            output += bytes[base..<min(base + sectorSize, bytes.count)]
            sector = fat[sector]
        }
        return output
    }
}

extension Array where Element == UInt8 {
    func u16(_ index: Int) -> Int { Int(self[index]) | Int(self[index + 1]) << 8 }
    func u32(_ index: Int) -> Int { u16(index) | u16(index + 2) << 16 }
}
