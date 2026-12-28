#if os(macOS)
import AppKit
import CoreServices

/// Objeto de um dicionário de scripting. Os argumentos viajam como dados tipados: nunca se compõe código AppleScript.
indirect enum ScriptObject: Sendable, Equatable {
    case application
    case property(String, of: ScriptObject)
    case named(String, type: String)
    case every(String)

    var descriptor: NSAppleEventDescriptor {
        let want: String, form: String, key: NSAppleEventDescriptor, parent: ScriptObject
        switch self {
        case .application: return .null()
        case .property(let code, let owner): (want, form, key, parent) = ("prop", "prop", .init(typeCode: code.fourCharCode), owner)
        case .named(let name, let type): (want, form, key, parent) = (type, "name", .init(string: name), .application)
        case .every(let type):
            var all = "all ".fourCharCode
            // `absoluteOrdinal` não tem construtor próprio.
            key = NSAppleEventDescriptor(descriptorType: "abso".fourCharCode, bytes: &all, length: 4) ?? .null()
            (want, form, parent) = (type, "indx", .application)
        }
        let record = NSAppleEventDescriptor.record()
        record.setDescriptor(.init(typeCode: want.fourCharCode), forKeyword: "want".fourCharCode)
        record.setDescriptor(.init(enumCode: form.fourCharCode), forKeyword: "form".fourCharCode)
        record.setDescriptor(key, forKeyword: "seld".fourCharCode)
        record.setDescriptor(parent.descriptor, forKeyword: "from".fourCharCode)
        return record.coerce(toDescriptorType: "obj ".fourCharCode) ?? record
    }
}

struct ScriptEvent: Sendable, Equatable {
    var target: String
    /// Classe e identificador juntos, como no dicionário da app ("hookPlPs").
    var code: String
    var object: ScriptObject?
    var input: String?

    static func get(_ object: ScriptObject, from target: String) -> ScriptEvent {
        ScriptEvent(target: target, code: "coregetd", object: object)
    }

    func descriptor(address: NSAppleEventDescriptor) -> NSAppleEventDescriptor {
        let event = NSAppleEventDescriptor(
            eventClass: String(code.prefix(4)).fourCharCode, eventID: String(code.suffix(4)).fourCharCode,
            targetDescriptor: address, returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
        if let object { event.setParam(object.descriptor, forKeyword: keyDirectObject) }
        if let input { event.setParam(.init(string: input), forKeyword: "inpt".fourCharCode) }
        return event
    }
}

enum ScriptReply: Sendable, Equatable {
    case none
    case text(String)
    case number(Double)
    case code(String)
    case texts([String])

    init(_ d: NSAppleEventDescriptor?) {
        guard let d else { self = .none; return }
        switch d.descriptorType {
        case typeAEList: self = .texts(d.numberOfItems == 0 ? [] : (1...d.numberOfItems).compactMap { d.atIndex($0)?.stringValue })
        case typeEnumerated: self = .code(d.enumCodeValue.fourCharString)
        case typeSInt16, typeSInt32, typeSInt64, typeUInt32, typeIEEE32BitFloatingPoint, typeIEEE64BitFloatingPoint: self = .number(d.doubleValue)
        default: self = d.stringValue.map(ScriptReply.text) ?? .none
        }
    }

    var text: String? { if case .text(let s) = self { s } else { nil } }
    var number: Double? { if case .number(let n) = self, n.isFinite { n } else { nil } }
}

struct ScriptError: Error, Equatable {
    var status: Int
    var isDenied: Bool { status == errAEEventNotPermitted || status == errAEEventWouldRequireUserConsent }
    var isTimeout: Bool { status == errAETimeout }
    var isMissingObject: Bool { status == errAENoSuchObject }
    /// O pedido não chegou a ser executado, por isso pode tentar-se outra via sem repetir a ação.
    var wasNotDelivered: Bool { isDenied || [procNotFound, errAEPrivilegeError, errAETargetAddressNotPermitted].contains(status) }
}

protocol ScriptSending: Sendable {
    func send(_ event: ScriptEvent, timeout: TimeInterval) async throws -> ScriptReply
    /// `ask` mostra o pedido do sistema se ainda não houve resposta.
    func permission(for target: String, ask: Bool) async -> PermissionStatus
}

public enum PermissionStatus: Sendable, Equatable {
    case granted, denied, notAsked
    /// O macOS só responde com a outra app aberta.
    case appNotRunning
}

/// Os envios bloqueiam até haver resposta, por isso correm fora do ator principal.
final class SystemScriptSender: ScriptSending {
    private let queue: OperationQueue = {
        let q = OperationQueue()
        q.maxConcurrentOperationCount = 8
        q.qualityOfService = .userInitiated
        return q
    }()
    private let address: @Sendable (String) -> NSAppleEventDescriptor

    init(address: @escaping @Sendable (String) -> NSAppleEventDescriptor = { NSAppleEventDescriptor(bundleIdentifier: $0) }) {
        self.address = address
    }

    func send(_ event: ScriptEvent, timeout: TimeInterval) async throws -> ScriptReply {
        try await withCheckedThrowingContinuation { continuation in
            queue.addOperation { [address] in
                continuation.resume(with: Result {
                    let reply: NSAppleEventDescriptor
                    do {
                        reply = try event.descriptor(address: address(event.target)).sendEvent(options: [.waitForReply, .canInteract], timeout: timeout)
                    } catch { throw ScriptError(status: (error as NSError).code) }
                    let status = Int(reply.paramDescriptor(forKeyword: keyErrorNumber)?.int32Value ?? 0)
                    if status != 0 { throw ScriptError(status: status) }
                    return ScriptReply(reply.paramDescriptor(forKeyword: keyDirectObject))
                })
            }
        }
    }

    func permission(for target: String, ask: Bool) async -> PermissionStatus {
        await withCheckedContinuation { continuation in
            // Fila própria: esperar pela resposta do utilizador não pode prender os outros envios.
            DispatchQueue.global(qos: .userInitiated).async { [address] in
                let descriptor = address(target)
                let status = AEDeterminePermissionToAutomateTarget(descriptor.aeDesc, typeWildCard, typeWildCard, ask)
                let answer: PermissionStatus = switch Int(status) {
                case Int(noErr): .granted
                case procNotFound: .appNotRunning
                case errAEEventWouldRequireUserConsent: .notAsked
                default: .denied
                }
                continuation.resume(returning: answer)
            }
        }
    }
}

extension String {
    var fourCharCode: FourCharCode { utf8.reduce(0) { $0 << 8 | FourCharCode($1) } }
}

extension FourCharCode {
    var fourCharString: String { String(decoding: [24, 16, 8, 0].map { UInt8(truncatingIfNeeded: self >> $0) }, as: UTF8.self) }
}
#endif
