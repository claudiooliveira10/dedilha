#if os(macOS)
import AudioToolbox
import CoreAudio
import PainelModel

enum AudioScope: CaseIterable { case output, input }

@MainActor protocol AudioHardware: AnyObject {
    func defaultDevice(_ scope: AudioScope) -> AudioObjectID?
    /// `nil` quando o aparelho não tem o controlo.
    func volume(_ device: AudioObjectID, _ scope: AudioScope) -> Double?
    func setVolume(_ value: Double, _ device: AudioObjectID, _ scope: AudioScope) -> Bool
    func isMuted(_ device: AudioObjectID, _ scope: AudioScope) -> Bool?
    func setMuted(_ value: Bool, _ device: AudioObjectID, _ scope: AudioScope) -> Bool
    func observe(_ onChange: @escaping @MainActor () -> Void)
    func stopObserving()
}

/// Regras de volume e silêncio sobre os aparelhos predefinidos.
@MainActor final class AudioControl {
    static let step = 1.0 / 16
    private let hardware: any AudioHardware
    /// Volume anterior dos aparelhos sem silêncio próprio, que se silenciam com volume zero.
    private var volumeBeforeMute: [AudioObjectID: Double] = [:]

    init(_ hardware: any AudioHardware) { self.hardware = hardware }

    var volume: Double? { hardware.defaultDevice(.output).flatMap { hardware.volume($0, .output) } }

    func isMuted(_ scope: AudioScope) -> Bool? {
        guard let device = hardware.defaultDevice(scope) else { return nil }
        return hardware.isMuted(device, scope) ?? hardware.volume(device, scope).map { $0 == 0 }
    }

    func perform(_ command: VolumeCommand) -> ActionOutcome {
        switch command {
        case .toggleMute: return toggleMute(.output)
        case .up, .down:
            guard let volume else { return .failed(.unsupportedDevice) }
            let steps = (volume / Self.step).rounded() + (command == .up ? 1 : -1)
            return setVolume(steps * Self.step, unmutes: command == .up)
        case .set(let value):
            guard value.isFinite else { return .failed(.unknown) }
            return setVolume(value, unmutes: value > 0)
        }
    }

    func toggleMute(_ scope: AudioScope) -> ActionOutcome {
        guard let device = hardware.defaultDevice(scope), let muted = isMuted(scope) else { return .failed(.unsupportedDevice) }
        if hardware.isMuted(device, scope) != nil, hardware.setMuted(!muted, device, scope) { return .done }
        guard let volume = hardware.volume(device, scope) else { return .failed(.unsupportedDevice) }
        let target = volume > 0 ? 0 : volumeBeforeMute[device] ?? 0.5
        guard hardware.setVolume(target, device, scope) else { return .failed(.unsupportedDevice) }
        volumeBeforeMute[device] = volume > 0 ? volume : nil
        return .done
    }

    private func setVolume(_ value: Double, unmutes: Bool) -> ActionOutcome {
        guard let device = hardware.defaultDevice(.output),
              hardware.setVolume(min(max(value, 0), 1), device, .output) else { return .failed(.unsupportedDevice) }
        if unmutes, hardware.isMuted(device, .output) == true, !hardware.setMuted(false, device, .output) { return .failed(.unsupportedDevice) }
        return .done
    }
}

@MainActor final class CoreAudioHardware: AudioHardware {
    private struct Listener {
        var object: AudioObjectID
        var address: AudioObjectPropertyAddress
        var block: AudioObjectPropertyListenerBlock
    }
    private static let system = AudioObjectID(kAudioObjectSystemObject)
    private var systemListeners: [Listener] = []
    private var deviceListeners: [Listener] = []
    private var onChange: (@MainActor () -> Void)?

    func defaultDevice(_ scope: AudioScope) -> AudioObjectID? {
        let id: AudioObjectID? = read(Self.system, Self.defaultDeviceAddress(scope), initial: kAudioObjectUnknown)
        return id == kAudioObjectUnknown ? nil : id
    }

    func volume(_ device: AudioObjectID, _ scope: AudioScope) -> Double? {
        read(device, Self.volumeAddress(scope), initial: Float32(0)).map(Double.init)
    }

    func setVolume(_ value: Double, _ device: AudioObjectID, _ scope: AudioScope) -> Bool {
        write(device, Self.volumeAddress(scope), Float32(value))
    }

    func isMuted(_ device: AudioObjectID, _ scope: AudioScope) -> Bool? {
        read(device, Self.muteAddress(scope), initial: UInt32(0)).map { $0 != 0 }
    }

    func setMuted(_ value: Bool, _ device: AudioObjectID, _ scope: AudioScope) -> Bool {
        write(device, Self.muteAddress(scope), UInt32(value ? 1 : 0))
    }

    func observe(_ onChange: @escaping @MainActor () -> Void) {
        stopObserving()
        self.onChange = onChange
        systemListeners = AudioScope.allCases.compactMap { scope in
            listen(Self.system, Self.defaultDeviceAddress(scope)) { $0.observeDevices() }
        }
        observeDevices()
    }

    func stopObserving() {
        onChange = nil
        remove(&systemListeners)
        remove(&deviceListeners)
    }

    private func observeDevices() {
        remove(&deviceListeners)
        for scope in AudioScope.allCases {
            guard let device = defaultDevice(scope) else { continue }
            deviceListeners += [Self.volumeAddress(scope), Self.muteAddress(scope)].compactMap { listen(device, $0) { _ in } }
        }
    }

    private func listen(_ object: AudioObjectID, _ address: AudioObjectPropertyAddress, first: @escaping @MainActor (CoreAudioHardware) -> Void) -> Listener? {
        var address = address
        guard AudioObjectHasProperty(object, &address) else { return nil }
        let block: AudioObjectPropertyListenerBlock = { @Sendable [weak self] _, _ in
            MainActor.assumeIsolated {
                guard let self, let onChange = self.onChange else { return }
                first(self)
                onChange()
            }
        }
        guard AudioObjectAddPropertyListenerBlock(object, &address, .main, block) == noErr else { return nil }
        return Listener(object: object, address: address, block: block)
    }

    private func remove(_ listeners: inout [Listener]) {
        for var l in listeners { AudioObjectRemovePropertyListenerBlock(l.object, &l.address, .main, l.block) }
        listeners = []
    }

    private func read<T: BitwiseCopyable>(_ object: AudioObjectID, _ address: AudioObjectPropertyAddress, initial: T) -> T? {
        var address = address, value = initial, size = UInt32(MemoryLayout<T>.size)
        guard AudioObjectHasProperty(object, &address),
              AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr else { return nil }
        return value
    }

    private func write<T: BitwiseCopyable>(_ object: AudioObjectID, _ address: AudioObjectPropertyAddress, _ value: T) -> Bool {
        var address = address, value = value, settable = DarwinBoolean(false)
        guard AudioObjectHasProperty(object, &address),
              AudioObjectIsPropertySettable(object, &address, &settable) == noErr, settable.boolValue else { return false }
        return AudioObjectSetPropertyData(object, &address, 0, nil, UInt32(MemoryLayout<T>.size), &value) == noErr
    }

    private static func defaultDeviceAddress(_ scope: AudioScope) -> AudioObjectPropertyAddress {
        address(scope == .output ? kAudioHardwarePropertyDefaultOutputDevice : kAudioHardwarePropertyDefaultInputDevice, kAudioObjectPropertyScopeGlobal)
    }
    private static func volumeAddress(_ scope: AudioScope) -> AudioObjectPropertyAddress {
        address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, scope == .output ? kAudioDevicePropertyScopeOutput : kAudioDevicePropertyScopeInput)
    }
    private static func muteAddress(_ scope: AudioScope) -> AudioObjectPropertyAddress {
        address(kAudioDevicePropertyMute, scope == .output ? kAudioDevicePropertyScopeOutput : kAudioDevicePropertyScopeInput)
    }
    private static func address(_ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }
}
#endif
