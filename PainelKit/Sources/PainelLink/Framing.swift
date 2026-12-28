import Foundation

/// Cabeçalho de 8 bytes: versão, tipo, 2 reservados e comprimento (big-endian).
enum FrameKind: UInt8 {
    case pairing = 1
    case message = 2
    /// Mensagens grandes seguem em blocos, para não atrasar os toques.
    case bulkPart = 3
    case bulkEnd = 4
}

struct Frame: Equatable {
    static let version: UInt8 = 1
    static let headerSize = 8
    static let maxUnauthorised = 4 * 1024
    static let maxBody = 64 * 1024
    static let maxBulk = 16 * 1024 * 1024

    var kind: FrameKind
    var body: Data

    var encoded: Data {
        let n = UInt32(body.count)
        return Data([Self.version, kind.rawValue, 0, 0, UInt8(n >> 24), UInt8(n >> 16 & 255), UInt8(n >> 8 & 255), UInt8(n & 255)]) + body
    }
}

enum FrameError: Error { case badHeader, tooLarge }

struct FrameReader {
    private var buffer = Data()

    mutating func append(_ data: Data) { buffer.append(data) }

    /// Recusa pelo cabeçalho, antes de guardar o corpo.
    mutating func next(limit: Int) throws -> Frame? {
        guard buffer.count >= Frame.headerSize else { return nil }
        let header = [UInt8](buffer.prefix(Frame.headerSize))
        guard header[0] == Frame.version, let kind = FrameKind(rawValue: header[1]) else { throw FrameError.badHeader }
        let length = header[4...].reduce(0) { $0 << 8 | Int($1) }
        guard length <= limit else { throw FrameError.tooLarge }
        guard buffer.count >= Frame.headerSize + length else { return nil }
        let body = Data(buffer.dropFirst(Frame.headerSize).prefix(length))
        buffer = Data(buffer.dropFirst(Frame.headerSize + length))
        return Frame(kind: kind, body: body)
    }
}
