import Foundation

public struct AssemblyResult {
    public let words: [UInt32]
    public let lineMap: [UInt32: String]
}

public enum AssemblerError: LocalizedError {
    case syntax(Int, String)
    public var errorDescription: String? {
        if case .syntax(let line, let msg) = self { return "Line \(line): \(msg)" }
        return "Assembly error"
    }
}

/// Two-pass RV32IM assembler supporting ABI register names, labels, and common pseudo-instructions.
public enum RV32Assembler {
    private static let regMap: [String: UInt32] = {
        var m: [String: UInt32] = [:]
        for i in 0..<32 {
            m["x\(i)"] = UInt32(i)
            m[RV32IM.abiNames[i]] = UInt32(i)
        }
        m["fp"] = 8
        return m
    }()

    public static func assemble(_ source: String) throws -> AssemblyResult {
        var labels: [String: UInt32] = [:]
        var expanded: [(addr: UInt32, lineNo: Int, op: String, args: [String], raw: String)] = []
        var addr: UInt32 = 0

        let lines = source.components(separatedBy: .newlines)
        for (idx, rawLine) in lines.enumerated() {
            let lineNo = idx + 1
            var clean = rawLine.components(separatedBy: "#").first ?? ""
            clean = clean.components(separatedBy: "//").first ?? ""
            clean = clean.trimmingCharacters(in: .whitespacesAndNewlines)
            if clean.isEmpty { continue }

            while let colon = clean.firstIndex(of: ":") {
                let lbl = String(clean[..<colon]).trimmingCharacters(in: .whitespaces)
                labels[lbl] = addr
                clean = String(clean[clean.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
            }
            if clean.isEmpty { continue }

            let parts = clean.split(maxSplits: 1, whereSeparator: { $0 == " " || $0 == "\t" })
            let op = String(parts[0]).lowercased()
            let argStr = parts.count > 1 ? String(parts[1]) : ""
            let args = argStr.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }

            // Expand pseudo-instruction `li rd, imm` into 1 or 2 instructions
            if op == "li", args.count == 2, let val = parseImm(args[1], labels: [:]) {
                if val >= -2048 && val <= 2047 {
                    expanded.append((addr, lineNo, "addi", [args[0], "zero", "\(val)"], clean))
                    addr &+= 4
                } else {
                    let lo = Int32(Int16(truncatingIfNeeded: val & 0xFFF) << 4) >> 4
                    let hi = (val &- lo) >> 12
                    expanded.append((addr, lineNo, "lui", [args[0], "\(hi & 0xFFFFF)"], "\(clean) [hi]"))
                    addr &+= 4
                    expanded.append((addr, lineNo, "addi", [args[0], args[0], "\(lo)"], "\(clean) [lo]"))
                    addr &+= 4
                }
            } else {
                expanded.append((addr, lineNo, op, args, clean))
                addr &+= 4
            }
        }

        var words: [UInt32] = []
        var lineMap: [UInt32: String] = [:]

        for item in expanded {
            let w = try encode(op: item.op, args: item.args, pc: item.addr, labels: labels, lineNo: item.lineNo)
            words.append(w)
            lineMap[item.addr] = item.raw
        }
        return AssemblyResult(words: words, lineMap: lineMap)
    }

    private static func reg(_ s: String, _ line: Int) throws -> UInt32 {
        guard let r = regMap[s.lowercased()] else { throw AssemblerError.syntax(line, "Unknown register '\(s)'") }
        return r
    }

    private static func parseImm(_ s: String, labels: [String: UInt32]) -> Int32? {
        let t = s.trimmingCharacters(in: .whitespaces)
        if let lbl = labels[t] { return Int32(bitPattern: lbl) }
        if t.hasPrefix("0x") || t.hasPrefix("0X") {
            if let u = UInt32(t.dropFirst(2), radix: 16) { return Int32(bitPattern: u) }
        }
        if t.hasPrefix("-0x") || t.hasPrefix("-0X") {
            if let u = UInt32(t.dropFirst(3), radix: 16) { return -Int32(bitPattern: u) }
        }
        return Int32(t)
    }

    private static func parseMem(_ s: String, _ line: Int) throws -> (Int32, UInt32) {
        guard let l = s.firstIndex(of: "("), let r = s.firstIndex(of: ")") else {
            throw AssemblerError.syntax(line, "Expected imm(rs1), got '\(s)'")
        }
        let offStr = String(s[..<l]).trimmingCharacters(in: .whitespaces)
        let rStr = String(s[s.index(after: l)..<r]).trimmingCharacters(in: .whitespaces)
        let off = offStr.isEmpty ? 0 : (parseImm(offStr, labels: [:]) ?? 0)
        return (off, try reg(rStr, line))
    }

    private static func encR(_ opcode: UInt32, _ rd: UInt32, _ f3: UInt32, _ rs1: UInt32, _ rs2: UInt32, _ f7: UInt32) -> UInt32 {
        (f7 << 25) | (rs2 << 20) | (rs1 << 15) | (f3 << 12) | (rd << 7) | opcode
    }
    private static func encI(_ opcode: UInt32, _ rd: UInt32, _ f3: UInt32, _ rs1: UInt32, _ imm: Int32) -> UInt32 {
        ((UInt32(bitPattern: imm) & 0xFFF) << 20) | (rs1 << 15) | (f3 << 12) | (rd << 7) | opcode
    }
    private static func encS(_ opcode: UInt32, _ f3: UInt32, _ rs1: UInt32, _ rs2: UInt32, _ imm: Int32) -> UInt32 {
        let u = UInt32(bitPattern: imm)
        return (((u >> 5) & 0x7F) << 25) | (rs2 << 20) | (rs1 << 15) | (f3 << 12) | ((u & 0x1F) << 7) | opcode
    }
    private static func encB(_ f3: UInt32, _ rs1: UInt32, _ rs2: UInt32, _ off: Int32) -> UInt32 {
        let u = UInt32(bitPattern: off)
        return (((u >> 12) & 1) << 31) | (((u >> 5) & 0x3F) << 25) | (rs2 << 20) | (rs1 << 15) | (f3 << 12) | (((u >> 1) & 0xF) << 8) | (((u >> 11) & 1) << 7) | 0x63
    }
    private static func encJ(_ rd: UInt32, _ off: Int32) -> UInt32 {
        let u = UInt32(bitPattern: off)
        return (((u >> 20) & 1) << 31) | (((u >> 1) & 0x3FF) << 21) | (((u >> 11) & 1) << 20) | (((u >> 12) & 0xFF) << 12) | (rd << 7) | 0x6F
    }

    private static func encode(op: String, args: [String], pc: UInt32, labels: [String: UInt32], lineNo: Int) throws -> UInt32 {
        func imm(_ idx: Int) throws -> Int32 {
            guard idx < args.count, let v = parseImm(args[idx], labels: labels) else {
                throw AssemblerError.syntax(lineNo, "Invalid immediate")
            }
            return v
        }
        func rel(_ idx: Int) throws -> Int32 {
            guard idx < args.count else { throw AssemblerError.syntax(lineNo, "Missing branch target") }
            if let target = labels[args[idx]] { return Int32(bitPattern: target &- pc) }
            guard let v = parseImm(args[idx], labels: labels) else { throw AssemblerError.syntax(lineNo, "Unknown label '\(args[idx])'") }
            return v
        }

        switch op {
        case "nop": return encI(0x13, 0, 0, 0, 0)
        case "mv": return encI(0x13, try reg(args[0], lineNo), 0, try reg(args[1], lineNo), 0)
        case "ret": return encI(0x67, 0, 0, 1, 0)
        case "j": return encJ(0, try rel(0))
        case "ecall": return 0x0000_0073
        case "ebreak": return 0x0010_0073
        case "lui": return ((UInt32(bitPattern: try imm(1)) & 0xFFFFF) << 12) | (try reg(args[0], lineNo) << 7) | 0x37
        case "auipc": return ((UInt32(bitPattern: try imm(1)) & 0xFFFFF) << 12) | (try reg(args[0], lineNo) << 7) | 0x17
        case "jal":
            if args.count == 1 { return encJ(1, try rel(0)) }
            return encJ(try reg(args[0], lineNo), try rel(1))
        case "jalr": return encI(0x67, try reg(args[0], lineNo), 0, try reg(args[1], lineNo), args.count > 2 ? try imm(2) : 0)
        case "addi": return encI(0x13, try reg(args[0], lineNo), 0, try reg(args[1], lineNo), try imm(2))
        case "slti": return encI(0x13, try reg(args[0], lineNo), 2, try reg(args[1], lineNo), try imm(2))
        case "xori": return encI(0x13, try reg(args[0], lineNo), 4, try reg(args[1], lineNo), try imm(2))
        case "ori":  return encI(0x13, try reg(args[0], lineNo), 6, try reg(args[1], lineNo), try imm(2))
        case "andi": return encI(0x13, try reg(args[0], lineNo), 7, try reg(args[1], lineNo), try imm(2))
        case "slli": return encI(0x13, try reg(args[0], lineNo), 1, try reg(args[1], lineNo), try imm(2) & 0x1F)
        case "srli": return encI(0x13, try reg(args[0], lineNo), 5, try reg(args[1], lineNo), try imm(2) & 0x1F)
        case "srai": return encI(0x13, try reg(args[0], lineNo), 5, try reg(args[1], lineNo), (try imm(2) & 0x1F) | 0x400)
        case "add":  return encR(0x33, try reg(args[0], lineNo), 0, try reg(args[1], lineNo), try reg(args[2], lineNo), 0x00)
        case "sub":  return encR(0x33, try reg(args[0], lineNo), 0, try reg(args[1], lineNo), try reg(args[2], lineNo), 0x20)
        case "sll":  return encR(0x33, try reg(args[0], lineNo), 1, try reg(args[1], lineNo), try reg(args[2], lineNo), 0x00)
        case "slt":  return encR(0x33, try reg(args[0], lineNo), 2, try reg(args[1], lineNo), try reg(args[2], lineNo), 0x00)
        case "xor":  return encR(0x33, try reg(args[0], lineNo), 4, try reg(args[1], lineNo), try reg(args[2], lineNo), 0x00)
        case "srl":  return encR(0x33, try reg(args[0], lineNo), 5, try reg(args[1], lineNo), try reg(args[2], lineNo), 0x00)
        case "sra":  return encR(0x33, try reg(args[0], lineNo), 5, try reg(args[1], lineNo), try reg(args[2], lineNo), 0x20)
        case "or":   return encR(0x33, try reg(args[0], lineNo), 6, try reg(args[1], lineNo), try reg(args[2], lineNo), 0x00)
        case "and":  return encR(0x33, try reg(args[0], lineNo), 7, try reg(args[1], lineNo), try reg(args[2], lineNo), 0x00)
        case "mul":  return encR(0x33, try reg(args[0], lineNo), 0, try reg(args[1], lineNo), try reg(args[2], lineNo), 0x01)
        case "div":  return encR(0x33, try reg(args[0], lineNo), 4, try reg(args[1], lineNo), try reg(args[2], lineNo), 0x01)
        case "rem":  return encR(0x33, try reg(args[0], lineNo), 6, try reg(args[1], lineNo), try reg(args[2], lineNo), 0x01)
        case "beq":  return encB(0, try reg(args[0], lineNo), try reg(args[1], lineNo), try rel(2))
        case "bne":  return encB(1, try reg(args[0], lineNo), try reg(args[1], lineNo), try rel(2))
        case "blt":  return encB(4, try reg(args[0], lineNo), try reg(args[1], lineNo), try rel(2))
        case "bge":  return encB(5, try reg(args[0], lineNo), try reg(args[1], lineNo), try rel(2))
        case "lw":
            let (off, base) = try parseMem(args[1], lineNo)
            return encI(0x03, try reg(args[0], lineNo), 2, base, off)
        case "sw":
            let (off, base) = try parseMem(args[1], lineNo)
            return encS(0x23, 2, base, try reg(args[0], lineNo), off)
        default:
            throw AssemblerError.syntax(lineNo, "Unsupported instruction '\(op)'")
        }
    }
}
