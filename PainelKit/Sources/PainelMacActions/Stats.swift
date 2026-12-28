#if os(macOS)
import Darwin
import Foundation
import IOKit.ps
import PainelModel

/// Contadores do sistema num instante. A taxa resulta da diferença entre duas leituras.
struct StatsReading: Sendable {
    var time: ContinuousClock.Instant
    var busyTicks: UInt32, idleTicks: UInt32
    var memoryUsed: UInt64, memoryTotal: UInt64
    /// Por interface de rede; os contadores do sistema têm 32 bits e dão a volta.
    var bytesIn: [String: UInt32], bytesOut: [String: UInt32]
    var batteryLevel: Double?, isCharging: Bool?

    func stats(since old: StatsReading) -> SystemStats {
        let busy = Double(busyTicks &- old.busyTicks), idle = Double(idleTicks &- old.idleTicks)
        let elapsed = (time - old.time) / .seconds(1)
        func rate(_ new: [String: UInt32], _ old: [String: UInt32]) -> Double {
            guard elapsed > 0 else { return 0 }
            let bytes = new.reduce(0.0) { sum, item in sum + (old[item.key].map { Double(item.value &- $0) } ?? 0) }
            return bytes / elapsed
        }
        return SystemStats(cpu: busy + idle > 0 ? busy / (busy + idle) : 0, memoryUsed: memoryUsed, memoryTotal: memoryTotal,
                           bytesInPerSecond: rate(bytesIn, old.bytesIn), bytesOutPerSecond: rate(bytesOut, old.bytesOut),
                           batteryLevel: batteryLevel, isCharging: isCharging)
    }
}

protocol StatsReader: Sendable { func read() -> StatsReading? }

struct SystemStatsReader: StatsReader {
    func read() -> StatsReading? {
        guard let cpu = Self.cpuTicks(), let memory = Self.memoryUsed() else { return nil }
        let network = Self.networkBytes(), battery = Self.battery()
        return StatsReading(time: .now, busyTicks: cpu.busy, idleTicks: cpu.idle, memoryUsed: memory, memoryTotal: ProcessInfo.processInfo.physicalMemory,
                            bytesIn: network.received, bytesOut: network.sent, batteryLevel: battery?.level, isCharging: battery?.isCharging)
    }

    private static func cpuTicks() -> (busy: UInt32, idle: UInt32)? {
        var info = host_cpu_load_info()
        guard statistics(&info, { host, data, count in host_statistics(host, HOST_CPU_LOAD_INFO, data, count) }) else { return nil }
        // Ordem do sistema: utilizador, sistema, inativo, prioridade baixa.
        let t = info.cpu_ticks
        return (t.0 &+ t.1 &+ t.3, t.2)
    }

    /// Mesma conta do Monitor de Atividade: apps + reservada + comprimida.
    private static func memoryUsed() -> UInt64? {
        var info = vm_statistics64()
        guard statistics(&info, { host, data, count in host_statistics64(host, HOST_VM_INFO64, data, count) }) else { return nil }
        let apps = UInt64(info.internal_page_count) - min(UInt64(info.internal_page_count), UInt64(info.purgeable_count))
        return (apps + UInt64(info.wire_count) + UInt64(info.compressor_page_count)) * UInt64(getpagesize())
    }

    private static func statistics<T>(_ value: inout T, _ call: (host_t, host_info_t, UnsafeMutablePointer<mach_msg_type_number_t>) -> kern_return_t) -> Bool {
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        var count = mach_msg_type_number_t(MemoryLayout<T>.size / MemoryLayout<integer_t>.size)
        return withUnsafeMutablePointer(to: &value) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { call(host, $0, &count) }
        } == KERN_SUCCESS
    }

    /// Só interfaces físicas ("en"): o tráfego de uma VPN já passa por elas e contaria a dobrar.
    private static func networkBytes() -> (received: [String: UInt32], sent: [String: UInt32]) {
        var first: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&first) == 0 else { return ([:], [:]) }
        defer { freeifaddrs(first) }
        var received: [String: UInt32] = [:], sent: [String: UInt32] = [:]
        for item in sequence(first: first, next: { $0?.pointee.ifa_next }) {
            guard let entry = item?.pointee, entry.ifa_addr?.pointee.sa_family == UInt8(AF_LINK), let data = entry.ifa_data else { continue }
            let name = String(cString: entry.ifa_name)
            guard name.hasPrefix("en") else { continue }
            let counters = data.assumingMemoryBound(to: if_data.self).pointee
            received[name] = counters.ifi_ibytes
            sent[name] = counters.ifi_obytes
        }
        return (received, sent)
    }

    private static func battery() -> (level: Double, isCharging: Bool)? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for source in sources {
            guard let d = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  d[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let current = d[kIOPSCurrentCapacityKey] as? Double, let max = d[kIOPSMaxCapacityKey] as? Double, max > 0 else { continue }
            return (min(current / max, 1), d[kIOPSIsChargingKey] as? Bool ?? false)
        }
        return nil
    }
}
#endif
