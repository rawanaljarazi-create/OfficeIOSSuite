import Foundation

/// Full RV32IM virtual machine with 64KB RAM, memory-mapped 64x64 RGBA framebuffer, and UART console.
public final class RV32IM: ObservableObject {
    public static let ramSize = 65_536
    public static let fbBase: UInt32 = 0x1000_0000
    public static let fbWidth = 64
    public static let fbHeight = 64
    public static let uartBase: UInt32 = 0x2000_0000

    public var regs = [UInt32](repeating: 0, count: 32)
    public var prevRegs = [UInt32](repeating: 0, count: 32)
    public var pc: UInt32 = 0
    public var ram = [UInt8](repeating: 0, count: ramSize)
    public var framebuffer = [UInt32](repeating: 0xFF0A_0D18, count: fbWidth * fbHeight)
    public var consoleOutput: String = ""
    public var cycles: UInt64 = 0
    public var halted: Bool = false
    public var lastTrap: String? = nil

    public static let abiNames = [
        "zero","ra","sp","gp","tp","t0","t1","t2",
        "s0","s1","a0","a1","a2","a3","a4","a5",
        "a6","a7","s2","s3","s4","s5","s6","s7",
        "s8","s9","s10","s11","t3","t4","t5","t6"
    ]

    public init() { reset() }

    public func reset() {
        regs = [UInt32](repeating: 0, count: 32)
        prevRegs = regs
        regs[2] = UInt32(Self.ramSize - 16) // sp
        pc = 0
        ram = [UInt8](repeating: 0, count: Self.ramSize)
        framebuffer = [UInt32](repeating: 0xFF0A_0D18, count: Self.fbWidth * Self.fbHeight)
        consoleOutput = ""
        cycles = 0
        halted = false
        lastTrap = nil
    }

    public func load(words: [UInt32], at base: UInt32 = 0) {
        reset()
        for (i, w) in words.enumerated() {
            writeWord(base &+ UInt32(i * 4), w)
        }
        pc = base
    }

    @inline(__always)
    public func readByte(_ addr: UInt32) -> UInt8 {
        let idx = Int(addr)
        if idx >= 0 && idx < Self.ramSize { return ram[idx] }
        return 0
    }

    @inline(__always)
    public func readWord(_ addr: UInt32) -> UInt32 {
        let b0 = UInt32(readByte(addr))
        let b1 = UInt32(readByte(addr &+ 1)) << 8
        let b2 = UInt32(readByte(addr &+ 2)) << 16
        let b3 = UInt32(readByte(addr &+ 3)) << 24
        return b0 | b1 | b2 | b3
    }

    @inline(__always)
    public func writeByte(_ addr: UInt32, _ val: UInt8) {
        if addr == Self.uartBase {
            if let scalar = UnicodeScalar(Int(val)) {
                consoleOutput.append(Character(scalar))
            }
            return
        }
        let idx = Int(addr)
        if idx >= 0 && idx < Self.ramSize { ram[idx] = val }
    }

    @inline(__always)
    public func writeWord(_ addr: UInt32, _ val: UInt32) {
        if addr >= Self.fbBase && addr < Self.fbBase &+ UInt32(Self.fbWidth * Self.fbHeight * 4) {
            let pixelIdx = Int((addr &- Self.fbBase) >> 2)
            framebuffer[pixelIdx] = val
            return
        }
        if addr == Self.uartBase {
            consoleOutput.append("\(Int32(bitPattern: val))\n")
            return
        }
        writeByte(addr, UInt8(val & 0xFF))
        writeByte(addr &+ 1, UInt8((val >> 8) & 0xFF))
        writeByte(addr &+ 2, UInt8((val >> 16) & 0xFF))
        writeByte(addr &+ 3, UInt8((val >> 24) & 0xFF))
    }

    private func signExtend(_ val: UInt32, bits: Int) -> Int32 {
        let shift = 32 - bits
        return Int32(bitPattern: val << shift) >> shift
    }

    /// Execute one RV32IM instruction. Returns false when halted.
    @discardableResult
    public func step() -> Bool {
        guard !halted else { return false }
        prevRegs = regs
        let ins = readWord(pc)
        let opcode = ins & 0x7F
        let rd = Int((ins >> 7) & 0x1F)
        let funct3 = (ins >> 12) & 0x7
        let rs1 = Int((ins >> 15) & 0x1F)
        let rs2 = Int((ins >> 20) & 0x1F)
        let funct7 = (ins >> 25) & 0x7F

        var nextPC = pc &+ 4

        switch opcode {
        case 0x37: // LUI
            regs[rd] = ins & 0xFFFF_F000
        case 0x17: // AUIPC
            regs[rd] = pc &+ (ins & 0xFFFF_F000)
        case 0x6F: // JAL
            let imm20 = (ins >> 31) & 1
            let imm10_1 = (ins >> 21) & 0x3FF
            let imm11 = (ins >> 20) & 1
            let imm19_12 = (ins >> 12) & 0xFF
            let raw = (imm20 << 20) | (imm19_12 << 12) | (imm11 << 11) | (imm10_1 << 1)
            let off = signExtend(raw, bits: 21)
            regs[rd] = nextPC
            nextPC = UInt32(bitPattern: Int32(bitPattern: pc) &+ off)
        case 0x67: // JALR
            let off = signExtend(ins >> 20, bits: 12)
            let target = UInt32(bitPattern: Int32(bitPattern: regs[rs1]) &+ off) & ~1
            regs[rd] = nextPC
            nextPC = target
        case 0x63: // BRANCH
            let imm12 = (ins >> 31) & 1
            let imm10_5 = (ins >> 25) & 0x3F
            let imm4_1 = (ins >> 8) & 0xF
            let imm11 = (ins >> 7) & 1
            let raw = (imm12 << 12) | (imm11 << 11) | (imm10_5 << 5) | (imm4_1 << 1)
            let off = signExtend(raw, bits: 13)
            let a = regs[rs1], b = regs[rs2]
            let sa = Int32(bitPattern: a), sb = Int32(bitPattern: b)
            let take: Bool
            switch funct3 {
            case 0: take = a == b
            case 1: take = a != b
            case 4: take = sa < sb
            case 5: take = sa >= sb
            case 6: take = a < b
            case 7: take = a >= b
            default: take = false
            }
            if take { nextPC = UInt32(bitPattern: Int32(bitPattern: pc) &+ off) }
        case 0x03: // LOAD
            let off = signExtend(ins >> 20, bits: 12)
            let addr = UInt32(bitPattern: Int32(bitPattern: regs[rs1]) &+ off)
            switch funct3 {
            case 0: regs[rd] = UInt32(bitPattern: Int32(Int8(bitPattern: readByte(addr))))
            case 1:
                let lo = UInt16(readByte(addr)) | (UInt16(readByte(addr &+ 1)) << 8)
                regs[rd] = UInt32(bitPattern: Int32(Int16(bitPattern: lo)))
            case 2: regs[rd] = readWord(addr)
            case 4: regs[rd] = UInt32(readByte(addr))
            case 5: regs[rd] = UInt32(readByte(addr)) | (UInt32(readByte(addr &+ 1)) << 8)
            default: break
            }
        case 0x23: // STORE
            let imm11_5 = (ins >> 25) & 0x7F
            let imm4_0 = (ins >> 7) & 0x1F
            let off = signExtend((imm11_5 << 5) | imm4_0, bits: 12)
            let addr = UInt32(bitPattern: Int32(bitPattern: regs[rs1]) &+ off)
            switch funct3 {
            case 0: writeByte(addr, UInt8(regs[rs2] & 0xFF))
            case 1:
                writeByte(addr, UInt8(regs[rs2] & 0xFF))
                writeByte(addr &+ 1, UInt8((regs[rs2] >> 8) & 0xFF))
            case 2: writeWord(addr, regs[rs2])
            default: break
            }
        case 0x13: // OP-IMM
            let imm = signExtend(ins >> 20, bits: 12)
            let uimm = UInt32(bitPattern: imm)
            let shamt = uimm & 0x1F
            let a = regs[rs1]
            let sa = Int32(bitPattern: a)
            switch funct3 {
            case 0: regs[rd] = a &+ uimm
            case 2: regs[rd] = sa < imm ? 1 : 0
            case 3: regs[rd] = a < uimm ? 1 : 0
            case 4: regs[rd] = a ^ uimm
            case 6: regs[rd] = a | uimm
            case 7: regs[rd] = a & uimm
            case 1: regs[rd] = a << shamt
            case 5:
                regs[rd] = (funct7 == 0x20) ? UInt32(bitPattern: sa >> shamt) : (a >> shamt)
            default: break
            }
        case 0x33: // OP + M-extension
            let a = regs[rs1], b = regs[rs2]
            let sa = Int32(bitPattern: a), sb = Int32(bitPattern: b)
            if funct7 == 0x01 {
                switch funct3 {
                case 0: regs[rd] = a &* b
                case 1: regs[rd] = UInt32(truncatingIfNeeded: (Int64(sa) &* Int64(sb)) >> 32)
                case 2: regs[rd] = UInt32(truncatingIfNeeded: (Int64(sa) &* Int64(UInt64(b))) >> 32)
                case 3: regs[rd] = UInt32(truncatingIfNeeded: (UInt64(a) &* UInt64(b)) >> 32)
                case 4: regs[rd] = sb == 0 ? UInt32.max : (sa == Int32.min && sb == -1 ? UInt32(bitPattern: Int32.min) : UInt32(bitPattern: sa / sb))
                case 5: regs[rd] = b == 0 ? UInt32.max : a / b
                case 6: regs[rd] = sb == 0 ? a : (sa == Int32.min && sb == -1 ? 0 : UInt32(bitPattern: sa % sb))
                case 7: regs[rd] = b == 0 ? a : a % b
                default: break
                }
            } else {
                let shamt = b & 0x1F
                switch funct3 {
                case 0: regs[rd] = (funct7 == 0x20) ? (a &- b) : (a &+ b)
                case 1: regs[rd] = a << shamt
                case 2: regs[rd] = sa < sb ? 1 : 0
                case 3: regs[rd] = a < b ? 1 : 0
                case 4: regs[rd] = a ^ b
                case 5: regs[rd] = (funct7 == 0x20) ? UInt32(bitPattern: sa >> shamt) : (a >> shamt)
                case 6: regs[rd] = a | b
                case 7: regs[rd] = a & b
                default: break
                }
            }
        case 0x73: // SYSTEM (ECALL / EBREAK)
            let code = regs[17] // a7
            if code == 1 { // print int (a0)
                consoleOutput.append("\(Int32(bitPattern: regs[10]))\n")
            } else if code == 11 { // print char (a0)
                if let sc = UnicodeScalar(Int(regs[10] & 0xFF)) { consoleOutput.append(Character(sc)) }
            } else if code == 93 || code == 10 { // exit
                halted = true
                lastTrap = "ECALL exit(\(Int32(bitPattern: regs[10])))"
            } else {
                halted = true
                lastTrap = "EBREAK / HALT"
            }
        default:
            halted = true
            lastTrap = String(format: "Illegal opcode 0x%02X @ 0x%04X", opcode, pc)
        }

        regs[0] = 0
        pc = nextPC
        cycles &+= 1
        return !halted
    }

    public func run(steps: Int) {
        for _ in 0..<steps {
            if !step() { break }
        }
    }
}
