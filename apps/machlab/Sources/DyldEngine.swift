import Foundation
import MachO

struct DyldImageItem: Identifiable, Hashable {
    let id: UInt32
    let name: String
    let path: String
    let headerAddress: UInt
    let slide: Int
}

struct MachOSegmentInfo: Identifiable {
    let id = UUID()
    let name: String
    let vmAddr: UInt64
    let vmSize: UInt64
    let fileOff: UInt64
    let fileSize: UInt64
    let nsects: UInt32
    let prot: String
}

struct MachOLoadSummary {
    let magic: String
    let cpuType: String
    let fileType: String
    let commandCount: UInt32
    let flagsHex: String
    let uuid: String?
    let segments: [MachOSegmentInfo]
    let dylibs: [String]
    let otherCommands: [String]
}

enum DyldEngine {
    static func listLoadedImages() -> [DyldImageItem] {
        let count = _dyld_image_count()
        var items: [DyldImageItem] = []
        items.reserveCapacity(Int(count))
        for i in 0..<count {
            guard let cName = _dyld_get_image_name(i),
                  let hdr = _dyld_get_image_header(i) else { continue }
            let path = String(cString: cName)
            let shortName = (path as NSString).lastPathComponent
            let slide = _dyld_get_image_vmaddr_slide(i)
            items.append(DyldImageItem(
                id: i,
                name: shortName,
                path: path,
                headerAddress: UInt(bitPattern: hdr),
                slide: slide
            ))
        }
        return items
    }

    static func inspectLoadedImage(index: UInt32) -> MachOLoadSummary? {
        guard index < _dyld_image_count(),
              let hdr = _dyld_get_image_header(index) else { return nil }
        let raw = UnsafeRawPointer(hdr)
        return parseMachO(basePointer: raw, maxLength: nil)
    }

    static func inspectData(_ data: Data) -> MachOLoadSummary? {
        guard data.count >= MemoryLayout<mach_header_64>.size else { return nil }
        return data.withUnsafeBytes { rawBuf -> MachOLoadSummary? in
            guard let base = rawBuf.baseAddress else { return nil }
            return parseMachO(basePointer: base, maxLength: data.count)
        }
    }

    private static func parseMachO(basePointer: UnsafeRawPointer, maxLength: Int?) -> MachOLoadSummary? {
        let magicVal = basePointer.loadUnaligned(as: UInt32.self)
        guard magicVal == MH_MAGIC_64 || magicVal == MH_CIGAM_64 else {
            return nil
        }

        let hdr = basePointer.loadUnaligned(as: mach_header_64.self)
        let cmdCount = hdr.ncmds
        var offset = MemoryLayout<mach_header_64>.size

        var segments: [MachOSegmentInfo] = []
        var dylibs: [String] = []
        var others: [String] = []
        var uuidStr: String?

        let limit = maxLength ?? (offset + Int(hdr.sizeofcmds))

        for _ in 0..<cmdCount {
            if offset + MemoryLayout<load_command>.size > limit { break }
            let lc = basePointer.advanced(by: offset).loadUnaligned(as: load_command.self)
            let cmdSize = Int(lc.cmdsize)
            if cmdSize < MemoryLayout<load_command>.size || offset + cmdSize > limit { break }

            let cmdPtr = basePointer.advanced(by: offset)
            let cmd: UInt32 = lc.cmd

            switch cmd {
            case UInt32(truncatingIfNeeded: LC_SEGMENT_64):
                if cmdSize >= MemoryLayout<segment_command_64>.size {
                    let seg = cmdPtr.loadUnaligned(as: segment_command_64.self)
                    let segName = withUnsafeBytes(of: seg.segname) { buf -> String in
                        let trimmed = buf.prefix { $0 != 0 }
                        return String(decoding: trimmed, as: UTF8.self)
                    }
                    let prot = protString(seg.initprot) + "/" + protString(seg.maxprot)
                    segments.append(MachOSegmentInfo(
                        name: segName,
                        vmAddr: seg.vmaddr,
                        vmSize: seg.vmsize,
                        fileOff: seg.fileoff,
                        fileSize: seg.filesize,
                        nsects: seg.nsects,
                        prot: prot
                    ))
                }
            case UInt32(truncatingIfNeeded: LC_LOAD_DYLIB), UInt32(truncatingIfNeeded: LC_LOAD_WEAK_DYLIB), UInt32(truncatingIfNeeded: LC_REEXPORT_DYLIB), UInt32(truncatingIfNeeded: LC_ID_DYLIB):
                if cmdSize >= MemoryLayout<dylib_command>.size {
                    let dylib = cmdPtr.loadUnaligned(as: dylib_command.self)
                    let strOff = Int(dylib.dylib.name.offset)
                    if strOff > 0 && strOff < cmdSize {
                        let strLen = cmdSize - strOff
                        let bytes = UnsafeRawBufferPointer(start: cmdPtr.advanced(by: strOff), count: strLen)
                        let trimmed = bytes.prefix { $0 != 0 }
                        let path = String(decoding: trimmed, as: UTF8.self)
                        let tag = cmd == UInt32(truncatingIfNeeded: LC_ID_DYLIB) ? "[ID] " : (cmd == UInt32(truncatingIfNeeded: LC_LOAD_WEAK_DYLIB) ? "[WEAK] " : "")
                        dylibs.append(tag + path)
                    }
                }
            case UInt32(truncatingIfNeeded: LC_UUID):
                if cmdSize >= MemoryLayout<uuid_command>.size {
                    let u = cmdPtr.loadUnaligned(as: uuid_command.self)
                    uuidStr = UUID(uuid: u.uuid).uuidString
                }
            default:
                others.append(commandName(lc.cmd))
            }

            offset += cmdSize
        }

        return MachOLoadSummary(
            magic: String(format: "0x%08X (Mach-O 64)", magicVal),
            cpuType: cpuName(hdr.cputype),
            fileType: fileTypeName(hdr.filetype),
            commandCount: hdr.ncmds,
            flagsHex: String(format: "0x%08X", hdr.flags),
            uuid: uuidStr,
            segments: segments,
            dylibs: dylibs,
            otherCommands: others
        )
    }

    private static func protString(_ p: vm_prot_t) -> String {
        let r = (p & VM_PROT_READ) != 0 ? "r" : "-"
        let w = (p & VM_PROT_WRITE) != 0 ? "w" : "-"
        let x = (p & VM_PROT_EXECUTE) != 0 ? "x" : "-"
        return r + w + x
    }

    private static func cpuName(_ cpu: cpu_type_t) -> String {
        switch cpu {
        case CPU_TYPE_ARM64: return "ARM64"
        case CPU_TYPE_ARM64_32: return "ARM64_32"
        case CPU_TYPE_X86_64: return "x86_64"
        default: return String(format: "0x%X", cpu)
        }
    }

    private static func fileTypeName(_ ft: UInt32) -> String {
        switch Int32(bitPattern: ft) {
        case MH_EXECUTE: return "MH_EXECUTE"
        case MH_DYLIB: return "MH_DYLIB"
        case MH_BUNDLE: return "MH_BUNDLE"
        case MH_OBJECT: return "MH_OBJECT"
        case MH_DYLINKER: return "MH_DYLINKER"
        case MH_DSYM: return "MH_DSYM"
        default: return "Type \(ft)"
        }
    }

    private static func commandName(_ cmd: UInt32) -> String {
        switch cmd {
        case UInt32(truncatingIfNeeded: LC_SYMTAB): return "UInt32(truncatingIfNeeded: LC_SYMTAB)"
        case UInt32(truncatingIfNeeded: LC_DYSYMTAB): return "UInt32(truncatingIfNeeded: LC_DYSYMTAB)"
        case UInt32(truncatingIfNeeded: LC_LOAD_DYLINKER): return "UInt32(truncatingIfNeeded: LC_LOAD_DYLINKER)"
        case UInt32(truncatingIfNeeded: LC_CODE_SIGNATURE): return "UInt32(truncatingIfNeeded: LC_CODE_SIGNATURE)"
        case UInt32(truncatingIfNeeded: LC_FUNCTION_STARTS): return "UInt32(truncatingIfNeeded: LC_FUNCTION_STARTS)"
        case UInt32(truncatingIfNeeded: LC_DATA_IN_CODE): return "UInt32(truncatingIfNeeded: LC_DATA_IN_CODE)"
        case UInt32(truncatingIfNeeded: LC_MAIN): return "UInt32(truncatingIfNeeded: LC_MAIN)"
        case UInt32(truncatingIfNeeded: LC_BUILD_VERSION): return "UInt32(truncatingIfNeeded: LC_BUILD_VERSION)"
        case UInt32(truncatingIfNeeded: LC_SOURCE_VERSION): return "UInt32(truncatingIfNeeded: LC_SOURCE_VERSION)"
        case UInt32(truncatingIfNeeded: LC_DYLD_EXPORTS_TRIE): return "UInt32(truncatingIfNeeded: LC_DYLD_EXPORTS_TRIE)"
        case UInt32(truncatingIfNeeded: LC_DYLD_CHAINED_FIXUPS): return "UInt32(truncatingIfNeeded: LC_DYLD_CHAINED_FIXUPS)"
        case UInt32(truncatingIfNeeded: LC_RPATH): return "UInt32(truncatingIfNeeded: LC_RPATH)"
        case UInt32(truncatingIfNeeded: LC_ENCRYPTION_INFO_64): return "UInt32(truncatingIfNeeded: LC_ENCRYPTION_INFO_64)"
        default: return String(format: "LC_0x%X", cmd)
        }
    }
}

