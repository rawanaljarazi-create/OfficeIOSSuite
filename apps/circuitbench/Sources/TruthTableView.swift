import SwiftUI

struct TruthTableView: View {
    @EnvironmentObject var engine: LogicEngine
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let table = engine.truthTable()
        let hex = engine.truthTableHexValues()
        let hexCols = engine.hexColumnFlags()
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    header(table)
                    if table.rows.isEmpty {
                        Text(table.note)
                            .font(.system(size: 13, design: .monospaced))
                            .foregroundColor(CBTheme.muted)
                            .padding()
                    } else {
                        tableGrid(table, hex: hex, hexCols: hexCols)
                        if !table.note.isEmpty {
                            Text(table.note)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundColor(CBTheme.muted)
                        }
                        legend
                    }
                }
                .padding(16)
            }
            .background(CBTheme.background.ignoresSafeArea())
            .navigationTitle("Truth Table")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .navigationViewStyle(.stack)
        .preferredColorScheme(.dark)
    }

    private func header(_ table: LogicEngine.TruthTable) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(engine.presetName.uppercased())
                .font(.system(size: 12, weight: .bold, design: .monospaced))
                .foregroundColor(CBTheme.highAlt)
            Text("\(table.inputNames.count) input(s) · \(table.rows.count) combination(s) · simulated on a copy of the circuit")
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(CBTheme.muted)
        }
    }

    private func tableGrid(_ table: LogicEngine.TruthTable, hex: [[Int?]], hexCols: [Bool]) -> some View {
        ScrollView(.horizontal, showsIndicators: true) {
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    ForEach(Array(table.inputNames.enumerated()), id: \.offset) { _, name in
                        cell(name, color: CBTheme.highAlt, bold: true, input: true)
                    }
                    Rectangle().fill(CBTheme.panelEdge).frame(width: 2, height: 34)
                    ForEach(Array(table.outputNames.enumerated()), id: \.offset) { _, name in
                        cell(name, color: CBTheme.high, bold: true, input: false)
                    }
                }
                .background(CBTheme.panel)
                ForEach(Array(table.rows.enumerated()), id: \.offset) { rowIndex, row in
                    HStack(spacing: 0) {
                        ForEach(Array(row.0.enumerated()), id: \.offset) { _, v in
                            cell(v ? "1" : "0", color: v ? CBTheme.text : CBTheme.muted, bold: false, input: true)
                        }
                        Rectangle().fill(CBTheme.panelEdge).frame(width: 2, height: 32)
                        ForEach(Array(row.1.enumerated()), id: \.offset) { col, v in
                            outputCell(v, hexValue: hexValue(hex, rowIndex, col), isHex: col < hexCols.count ? hexCols[col] : false)
                        }
                    }
                    .background(rowIndex % 2 == 0 ? CBTheme.background : CBTheme.panel.opacity(0.55))
                }
            }
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(CBTheme.panelEdge, lineWidth: 1))
            .cornerRadius(8)
        }
    }

    private func hexValue(_ hex: [[Int?]], _ row: Int, _ col: Int) -> Int? {
        guard row < hex.count, col < hex[row].count else { return nil }
        return hex[row][col]
    }

    private func cell(_ text: String, color: Color, bold: Bool, input: Bool) -> some View {
        Text(text)
            .font(.system(size: 13, weight: bold ? .heavy : .medium, design: .monospaced))
            .foregroundColor(color)
            .frame(width: 62, height: bold ? 34 : 32)
    }

    private func outputCell(_ v: Bool, hexValue: Int?, isHex: Bool) -> some View {
        Group {
            if isHex, let h = hexValue {
                Text(String(h, radix: 16).uppercased())
                    .foregroundColor(CBTheme.high)
            } else {
                Text(v ? "1" : "0")
                    .foregroundColor(v ? CBTheme.background : CBTheme.muted)
                    .frame(width: 26, height: 22)
                    .background(RoundedRectangle(cornerRadius: 5).fill(v ? CBTheme.emerald : CBTheme.low.opacity(0.35)))
            }
        }
        .font(.system(size: 13, weight: .bold, design: .monospaced))
        .frame(width: 62, height: 32)
    }

    private var legend: some View {
        HStack(spacing: 14) {
            HStack(spacing: 5) {
                RoundedRectangle(cornerRadius: 4).fill(CBTheme.emerald).frame(width: 16, height: 14)
                Text("HIGH").font(.system(size: 10, design: .monospaced)).foregroundColor(CBTheme.muted)
            }
            HStack(spacing: 5) {
                RoundedRectangle(cornerRadius: 4).fill(CBTheme.low.opacity(0.35)).frame(width: 16, height: 14)
                Text("LOW").font(.system(size: 10, design: .monospaced)).foregroundColor(CBTheme.muted)
            }
        }
    }
}

extension LogicEngine {
    func hexColumnFlags() -> [Bool] {
        components.filter { $0.kind == .led || $0.kind == .sevenSegment }.map { $0.kind == .sevenSegment }
    }
}
