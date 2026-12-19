import Foundation
import Darwin
import Metal

struct VMStatsSnapshot {
    let totalBytes: UInt64
    let activeBytes: UInt64
    let wiredBytes: UInt64
    let compressedBytes: UInt64
    let freeBytes: UInt64
    let appResidentBytes: UInt64
    let appVirtualBytes: UInt64
}

struct MetalSnapshot {
    let available: Bool
    let name: String
    let unifiedMemory: Bool
    let recommendedWorkingSet: UInt64
    let maxBufferLength: Int
    let raytracing: Bool
    let dynamicLibraries: Bool
    let highestAppleFamily: String
}

struct NetInterfaceInfo: Identifiable {
    let id = UUID()
    let name: String
    let family: String
    let address: String
    let flags: String
}

enum SystemEngine {
    static func sysctlString(_ name: String) -> String {
        var size: size_t = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return "—" }
        var buf = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buf, &size, nil, 0) == 0 else { return "—" }
        return String(cString: buf)
    }

    static func sysctlUInt64(_ name: String) -> UInt64 {
        var value: UInt64 = 0
        var size = MemoryLayout<UInt64>.size
        if sysctlbyname(name, &value, &size, nil, 0) == 0 {
            return value
        }
        var value32: UInt32 = 0
        var size32 = MemoryLayout<UInt32>.size
        if sysctlbyname(name, &value32, &size32, nil, 0) == 0 {
            return UInt64(value32)
        }
        return 0
    }

    static func uptimeString() -> String {
        let secs = Int(ProcessInfo.processInfo.systemUptime)
        let days = secs / 86400
        let hrs = (secs % 86400) / 3600
        let mins = (secs % 3600) / 60
        let rem = secs % 60
        if days > 0 {
            return "\(days)d \(hrs)h \(mins)m \(rem)s"
        }
        return "\(hrs)h \(mins)m \(rem)s"
    }

    static func thermalStateString() -> String {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: return "Nominal"
        case .fair: return "Fair"
        case .serious: return "Serious"
        case .critical: return "Critical"
        @unknown default: return "Unknown"
        }
    }

    static func vmStats() -> VMStatsSnapshot {
        let total = ProcessInfo.processInfo.physicalMemory
        let pageSize = UInt64(vm_kernel_page_size)

        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let hostResult = withUnsafeMutablePointer(to: &stats) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                host_statistics64(mach_host_self(), HOST_VM_INFO64, intPtr, &count)
            }
        }

        let active: UInt64
        let wired: UInt64
        let compressed: UInt64
        let free: UInt64
        if hostResult == KERN_SUCCESS {
            active = UInt64(stats.active_count) * pageSize
            wired = UInt64(stats.wire_count) * pageSize
            compressed = UInt64(stats.compressor_page_count) * pageSize
            free = UInt64(stats.free_count + stats.speculative_count) * pageSize
        } else {
            active = 0; wired = 0; compressed = 0; free = 0
        }

        var taskInfo = mach_task_basic_info()
        var taskCount = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size / MemoryLayout<natural_t>.size)
        let taskResult = withUnsafeMutablePointer(to: &taskInfo) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(taskCount)) { intPtr in
                task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), intPtr, &taskCount)
            }
        }
        let resident = taskResult == KERN_SUCCESS ? UInt64(taskInfo.resident_size) : 0
        let virtualSize = taskResult == KERN_SUCCESS ? UInt64(taskInfo.virtual_size) : 0

        return VMStatsSnapshot(
            totalBytes: total,
            activeBytes: active,
            wiredBytes: wired,
            compressedBytes: compressed,
            freeBytes: free,
            appResidentBytes: resident,
            appVirtualBytes: virtualSize
        )
    }

    static func metalSnapshot() -> MetalSnapshot {
        guard let dev = MTLCreateSystemDefaultDevice() else {
            return MetalSnapshot(
                available: false, name: "Unavailable", unifiedMemory: false,
                recommendedWorkingSet: 0, maxBufferLength: 0,
                raytracing: false, dynamicLibraries: false, highestAppleFamily: "None"
            )
        }
        let families: [(MTLGPUFamily, String)] = [
            (.apple9, "Apple 9 (A17 Pro / A18 / M3+)"),
            (.apple8, "Apple 8 (A15 / A16 / M2)"),
            (.apple7, "Apple 7 (A14 / M1)"),
            (.apple6, "Apple 6 (A13)"),
            (.apple5, "Apple 5 (A12)"),
            (.apple4, "Apple 4 (A11)")
        ]
        let highest = families.first { dev.supportsFamily($0.0) }?.1 ?? "Apple Legacy"
        return MetalSnapshot(
            available: true,
            name: dev.name,
            unifiedMemory: dev.hasUnifiedMemory,
            recommendedWorkingSet: dev.recommendedMaxWorkingSetSize,
            maxBufferLength: dev.maxBufferLength,
            raytracing: dev.supportsRaytracing,
            dynamicLibraries: dev.supportsDynamicLibraries,
            highestAppleFamily: highest
        )
    }

    static func networkInterfaces() -> [NetInterfaceInfo] {
        var result: [NetInterfaceInfo] = []
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return result }
        defer { freeifaddrs(ifaddr) }

        var ptr: UnsafeMutablePointer<ifaddrs>? = first
        while let current = ptr {
            let iface = current.pointee
            if let sa = iface.ifa_addr {
                let family = Int32(sa.pointee.sa_family)
                if family == AF_INET || family == AF_INET6 {
                    var hostBuf = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                    let saLen = socklen_t(sa.pointee.sa_len)
                    if getnameinfo(sa, saLen, &hostBuf, socklen_t(hostBuf.count), nil, 0, NI_NUMERICHOST) == 0 {
                        let addr = String(cString: hostBuf)
                        let name = String(cString: iface.ifa_name)
                        let flagsVal = Int32(iface.ifa_flags)
                        var flagParts: [String] = []
                        if (flagsVal & IFF_UP) != 0 { flagParts.append("UP") }
                        if (flagsVal & IFF_RUNNING) != 0 { flagParts.append("RUN") }
                        if (flagsVal & IFF_LOOPBACK) != 0 { flagParts.append("LOOP") }
                        if (flagsVal & IFF_POINTOPOINT) != 0 { flagParts.append("P2P") }
                        result.append(NetInterfaceInfo(
                            name: name,
                            family: family == AF_INET ? "IPv4" : "IPv6",
                            address: addr,
                            flags: flagParts.joined(separator: ",")
                        ))
                    }
                }
            }
            ptr = iface.ifa_next
        }
        return result.sorted { $0.name < $1.name }
    }

    static func formatBytes(_ bytes: UInt64) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .memory
        return formatter.string(fromByteCount: Int64(min(bytes, UInt64(Int64.max))))
    }
}
