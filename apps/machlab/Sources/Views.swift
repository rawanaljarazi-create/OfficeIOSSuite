import SwiftUI
import UniformTypeIdentifiers

// MARK: - Shared UI Helpers

private struct KVRow: View {
    let key: String
    let value: String

    var body: some View {
        HStack(alignment: .top) {
            Text(key)
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
            Spacer(minLength: 12)
            Text(value)
                .font(.caption.monospaced())
                .multilineTextAlignment(.trailing)
                .textSelection(.enabled)
        }
    }
}

private struct MemoryBar: View {
    let stats: VMStatsSnapshot

    var body: some View {
        let total = max(Double(stats.totalBytes), 1)
        let activeFrac = min(Double(stats.activeBytes) / total, 1)
        let wiredFrac = min(Double(stats.wiredBytes) / total, 1 - activeFrac)
        let compFrac = min(Double(stats.compressedBytes) / total, 1 - activeFrac - wiredFrac)

        VStack(alignment: .leading, spacing: 6) {
            GeometryReader { geo in
                HStack(spacing: 1) {
                    Rectangle().fill(Color.mint).frame(width: geo.size.width * activeFrac)
                    Rectangle().fill(Color.orange).frame(width: geo.size.width * wiredFrac)
                    Rectangle().fill(Color.cyan).frame(width: geo.size.width * compFrac)
                    Rectangle().fill(Color.white.opacity(0.12))
                }
                .clipShape(RoundedRectangle(cornerRadius: 4))
            }
            .frame(height: 10)

            HStack(spacing: 12) {
                Label("Active \(SystemEngine.formatBytes(stats.activeBytes))", systemImage: "circle.fill")
                    .foregroundStyle(.mint)
                Label("Wired \(SystemEngine.formatBytes(stats.wiredBytes))", systemImage: "circle.fill")
                    .foregroundStyle(.orange)
                Label("Comp \(SystemEngine.formatBytes(stats.compressedBytes))", systemImage: "circle.fill")
                    .foregroundStyle(.cyan)
            }
            .font(.caption2.monospaced())
        }
    }
}

// MARK: - 1. System Telemetry View

struct SystemView: View {
    @State private var vm = SystemEngine.vmStats()
    @State private var uptime = SystemEngine.uptimeString()
    @State private var thermal = SystemEngine.thermalStateString()
    @State private var interfaces = SystemEngine.networkInterfaces()

    private let metal = SystemEngine.metalSnapshot()
    private let timer = Timer.publish(every: 1.5, on: .main, in: .common).autoconnect()

    var body: some View {
        NavigationStack {
            List {
                Section("Darwin & Silicon") {
                    KVRow(key: "Machine", value: SystemEngine.sysctlString("hw.machine"))
                    KVRow(key: "OS Build", value: SystemEngine.sysctlString("kern.osversion"))
                    KVRow(key: "OS Version", value: ProcessInfo.processInfo.operatingSystemVersionString)
                    KVRow(key: "CPU Cores", value: "\(ProcessInfo.processInfo.activeProcessorCount) active / \(ProcessInfo.processInfo.processorCount) total")
                    KVRow(key: "Physical RAM", value: SystemEngine.formatBytes(ProcessInfo.processInfo.physicalMemory))
                    KVRow(key: "Page Size", value: "\(vm_kernel_page_size) B")
                    KVRow(key: "Uptime", value: uptime)
                    KVRow(key: "Thermal", value: thermal)
                    KVRow(key: "Low Power", value: ProcessInfo.processInfo.isLowPowerModeEnabled ? "Enabled" : "Off")
                }

                Section("Mach VM & Process Memory") {
                    MemoryBar(stats: vm)
                        .padding(.vertical, 4)
                    KVRow(key: "Free + Spec", value: SystemEngine.formatBytes(vm.freeBytes))
                    KVRow(key: "App Resident", value: SystemEngine.formatBytes(vm.appResidentBytes))
                    KVRow(key: "App Virtual", value: SystemEngine.formatBytes(vm.appVirtualBytes))
                }

                Section("Metal GPU") {
                    KVRow(key: "Device", value: metal.name)
                    KVRow(key: "GPU Family", value: metal.highestAppleFamily)
                    KVRow(key: "Unified Memory", value: metal.unifiedMemory ? "Yes" : "No")
                    KVRow(key: "Rec. Working Set", value: SystemEngine.formatBytes(metal.recommendedWorkingSet))
                    KVRow(key: "Max Buffer", value: SystemEngine.formatBytes(UInt64(metal.maxBufferLength)))
                    KVRow(key: "Raytracing", value: metal.raytracing ? "Supported" : "No")
                    KVRow(key: "Dynamic Libs", value: metal.dynamicLibraries ? "Supported" : "No")
                }

                Section("Network Interfaces (\(interfaces.count))") {
                    ForEach(interfaces) { iface in
                        VStack(alignment: .leading, spacing: 2) {
                            HStack {
                                Text(iface.name)
                                    .font(.caption.monospaced().bold())
                                    .foregroundStyle(.mint)
                                Text(iface.family)
                                    .font(.caption2.monospaced())
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background(Color.white.opacity(0.1), in: Capsule())
                                Spacer()
                                Text(iface.flags)
                                    .font(.caption2.monospaced())
                                    .foregroundStyle(.secondary)
                            }
                            Text(iface.address)
                                .font(.caption.monospaced())
                                .textSelection(.enabled)
                        }
                    }
                }
            }
            .navigationTitle("MachLab · System")
            .onReceive(timer) { _ in
                vm = SystemEngine.vmStats()
                uptime = SystemEngine.uptimeString()
                thermal = SystemEngine.thermalStateString()
            }
            .toolbar {
                Button("Refresh") {
                    vm = SystemEngine.vmStats()
                    interfaces = SystemEngine.networkInterfaces()
                }
            }
        }
    }
}

// MARK: - 2. Live dyld & Mach-O Inspector

struct DyldView: View {
    @State private var images: [DyldImageItem] = DyldEngine.listLoadedImages()
    @State private var query = ""

    private var filtered: [DyldImageItem] {
        if query.isEmpty { return images }
        return images.filter {
            $0.name.localizedCaseInsensitiveContains(query) ||
            $0.path.localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        NavigationStack {
            List(filtered) { item in
                NavigationLink(value: item) {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text(item.name)
                                .font(.subheadline.monospaced().bold())
                            Spacer()
                            Text(String(format: "0x%llX", UInt64(item.headerAddress)))
                                .font(.caption2.monospaced())
                                .foregroundStyle(.mint)
                        }
                        Text(item.path)
                            .font(.caption2.monospaced())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
            }
            .searchable(text: $query, prompt: "Filter \(images.count) loaded images")
            .navigationTitle("dyld (\(images.count))")
            .navigationDestination(for: DyldImageItem.self) { item in
                DyldDetailView(item: item)
            }
        }
    }
}

struct DyldDetailView: View {
    let item: DyldImageItem
    @State private var summary: MachOLoadSummary?

    var body: some View {
        List {
            Section("Image") {
                KVRow(key: "Name", value: item.name)
                KVRow(key: "Header", value: String(format: "0x%llX", UInt64(item.headerAddress)))
                KVRow(key: "ASLR Slide", value: String(format: "0x%llX", UInt64(bitPattern: Int64(item.slide))))
                KVRow(key: "Path", value: item.path)
            }

            if let s = summary {
                MachOSummarySections(summary: s)
            } else {
                Text("Unable to parse Mach-O 64 header.")
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle(item.name)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            summary = DyldEngine.inspectLoadedImage(index: item.id)
        }
    }
}

private struct MachOSummarySections: View {
    let summary: MachOLoadSummary

    var body: some View {
        Section("Mach-O Header") {
            KVRow(key: "Magic", value: summary.magic)
            KVRow(key: "CPU", value: summary.cpuType)
            KVRow(key: "File Type", value: summary.fileType)
            KVRow(key: "Load Cmds", value: "\(summary.commandCount)")
            KVRow(key: "Flags", value: summary.flagsHex)
            if let uuid = summary.uuid {
                KVRow(key: "UUID", value: uuid)
            }
        }

        if !summary.segments.isEmpty {
            Section("Segments (\(summary.segments.count))") {
                ForEach(summary.segments) { seg in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text(seg.name)
                                .font(.caption.monospaced().bold())
                                .foregroundStyle(.mint)
                            Spacer()
                            Text(seg.prot)
                                .font(.caption2.monospaced())
                                .foregroundStyle(.orange)
                        }
                        Text(String(format: "VM 0x%llX (%@) · %d sections", seg.vmAddr, SystemEngine.formatBytes(seg.vmSize), seg.nsects))
                            .font(.caption2.monospaced())
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }

        if !summary.dylibs.isEmpty {
            Section("Linked Dylibs (\(summary.dylibs.count))") {
                ForEach(summary.dylibs, id: \.self) { lib in
                    Text(lib)
                        .font(.caption2.monospaced())
                        .textSelection(.enabled)
                }
            }
        }

        if !summary.otherCommands.isEmpty {
            Section("Other Load Commands (\(summary.otherCommands.count))") {
                Text(summary.otherCommands.joined(separator: ", "))
                    .font(.caption2.monospaced())
                    .foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - 3. Binary, Hex & Entropy Workbench

struct BinaryView: View {
    @State private var data: Data = Data()
    @State private var analysis: BinaryAnalysis?
    @State private var subTab = 0
    @State private var hexOffset = 0
    @State private var showPicker = false
    @State private var errorMsg: String?

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("View", selection: $subTab) {
                    Text("Overview").tag(0)
                    Text("Hex").tag(1)
                    Text("Strings").tag(2)
                    Text("Mach-O").tag(3)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.vertical, 8)

                if let err = errorMsg {
                    Text(err)
                        .font(.caption.monospaced())
                        .foregroundStyle(.red)
                        .padding(.horizontal)
                }

                if let a = analysis {
                    switch subTab {
                    case 0:
                        overviewList(a)
                    case 1:
                        hexPagerView()
                    case 2:
                        stringsList(a)
                    default:
                        List {
                            if let m = a.machO {
                                MachOSummarySections(summary: m)
                            } else {
                                Text("Loaded file is not a 64-bit Mach-O binary.")
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                } else {
                    ContentUnavailableView("Loading self binary...", systemImage: "doc.text.magnifyingglass")
                }
            }
            .navigationTitle("Binary Lab")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Self") { loadSelf() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Open File") { showPicker = true }
                }
            }
            .fileImporter(isPresented: $showPicker, allowedContentTypes: [.item, .data]) { result in
                switch result {
                case .success(let url):
                    let access = url.startAccessingSecurityScopedResource()
                    defer { if access { url.stopAccessingSecurityScopedResource() } }
                    do {
                        let loaded = try Data(contentsOf: url)
                        loadData(loaded, name: url.lastPathComponent)
                    } catch {
                        errorMsg = error.localizedDescription
                    }
                case .failure(let err):
                    errorMsg = err.localizedDescription
                }
            }
            .onAppear {
                if analysis == nil { loadSelf() }
            }
        }
    }

    private func loadSelf() {
        let (d, name) = BinaryAnalyzer.selfBinaryData()
        loadData(d, name: name)
    }

    private func loadData(_ d: Data, name: String) {
        errorMsg = nil
        data = d
        hexOffset = 0
        analysis = BinaryAnalyzer.analyze(data: d, fileName: name)
    }

    private func overviewList(_ a: BinaryAnalysis) -> some View {
        List {
            Section("File") {
                KVRow(key: "Name", value: a.fileName)
                KVRow(key: "Format", value: a.detectedFormat)
                KVRow(key: "Size", value: "\(a.sizeBytes) B (\(SystemEngine.formatBytes(UInt64(a.sizeBytes))))")
                KVRow(key: "Entropy", value: String(format: "%.3f / 8.000 bits", a.overallEntropy))
            }

            Section("Shannon Entropy Profile") {
                Canvas { ctx, size in
                    let bins = a.entropyBins
                    guard !bins.isEmpty else { return }
                    let w = size.width / CGFloat(bins.count)
                    for (idx, val) in bins.enumerated() {
                        let frac = CGFloat(min(max(val / 8.0, 0), 1))
                        let h = size.height * frac
                        let rect = CGRect(x: CGFloat(idx) * w, y: size.height - h, width: max(w - 1, 1), height: h)
                        let color: Color = val > 7.2 ? .red : (val > 5.5 ? .orange : .mint)
                        ctx.fill(Path(rect), with: .color(color))
                    }
                }
                .frame(height: 84)
                Text("Green < 5.5 (code/text) · Orange 5.5–7.2 (packed) · Red > 7.2 (encrypted/compressed)")
                    .font(.caption2.monospaced())
                    .foregroundStyle(.secondary)
            }

            Section("Digests") {
                VStack(alignment: .leading, spacing: 4) {
                    Text("SHA-256").font(.caption2.monospaced()).foregroundStyle(.secondary)
                    Text(a.sha256).font(.caption2.monospaced()).textSelection(.enabled)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("MD5").font(.caption2.monospaced()).foregroundStyle(.secondary)
                    Text(a.md5).font(.caption2.monospaced()).textSelection(.enabled)
                }
            }
        }
    }

    private func hexPagerView() -> some View {
        let pageBytes = 512
        let rows = BinaryAnalyzer.hexRows(data: data, offset: hexOffset, rowCount: 32)
        return VStack(spacing: 8) {
            HStack {
                Button("Prev") { hexOffset = max(0, hexOffset - pageBytes) }
                    .disabled(hexOffset == 0)
                Spacer()
                Text(String(format: "0x%06X / 0x%06X", hexOffset, max(0, data.count - 1)))
                    .font(.caption.monospaced())
                    .foregroundStyle(.mint)
                Spacer()
                Button("Next") {
                    if hexOffset + pageBytes < data.count { hexOffset += pageBytes }
                }
                .disabled(hexOffset + pageBytes >= data.count)
            }
            .padding(.horizontal)

            ScrollView([.horizontal, .vertical]) {
                Text(rows.joined(separator: "\n"))
                    .font(.system(size: 11, design: .monospaced))
                    .padding(12)
                    .textSelection(.enabled)
            }
        }
    }

    private func stringsList(_ a: BinaryAnalysis) -> some View {
        List(Array(a.strings.enumerated()), id: \.offset) { _, s in
            Text(s)
                .font(.caption.monospaced())
                .textSelection(.enabled)
        }
    }
}

// MARK: - 4. Local SQLite, Plist & JSON Inspector

struct DataInspectorView: View {
    @State private var inspector: SQLiteInspector?
    @State private var tables: [SQLiteTableInfo] = []
    @State private var sqlText = "SELECT * FROM binaries LIMIT 50;"
    @State private var queryResult: SQLiteQueryResult?
    @State private var formattedDoc: String?
    @State private var fileName = "machlab_sample.sqlite"
    @State private var showPicker = false

    var body: some View {
        NavigationStack {
            List {
                if let doc = formattedDoc {
                    Section("Formatted Plist / JSON (\(fileName))") {
                        ScrollView(.horizontal) {
                            Text(doc)
                                .font(.caption.monospaced())
                                .textSelection(.enabled)
                        }
                    }
                } else {
                    Section("Tables (\(tables.count)) · \(fileName)") {
                        ForEach(tables) { t in
                            Button {
                                sqlText = "SELECT * FROM \"\(t.name)\" LIMIT 50;"
                                runQuery()
                            } label: {
                                HStack {
                                    Text(t.name)
                                        .font(.caption.monospaced().bold())
                                        .foregroundStyle(.mint)
                                    Spacer()
                                    Text("\(t.rowCount) rows")
                                        .font(.caption2.monospaced())
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }

                    Section("Read-Only SQL Query") {
                        TextEditor(text: $sqlText)
                            .font(.caption.monospaced())
                            .frame(minHeight: 68)
                        Button("Run Query") { runQuery() }
                            .buttonStyle(.borderedProminent)
                    }

                    if let res = queryResult {
                        Section("Result (\(res.rows.count) rows)") {
                            if let err = res.error {
                                Text(err)
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.red)
                            } else {
                                ScrollView(.horizontal) {
                                    VStack(alignment: .leading, spacing: 6) {
                                        Text(res.columns.joined(separator: " | "))
                                            .font(.caption.monospaced().bold())
                                            .foregroundStyle(.mint)
                                        Divider()
                                        ForEach(Array(res.rows.enumerated()), id: \.offset) { _, row in
                                            Text(row.joined(separator: " | "))
                                                .font(.caption2.monospaced())
                                                .textSelection(.enabled)
                                        }
                                    }
                                    .padding(.vertical, 4)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("SQLite & Plist")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Sample DB") { loadSample() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Open File") { showPicker = true }
                }
            }
            .fileImporter(isPresented: $showPicker, allowedContentTypes: [.item, .data]) { result in
                guard case .success(let url) = result else { return }
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                fileName = url.lastPathComponent
                let tempCopy = FileManager.default.temporaryDirectory.appendingPathComponent(url.lastPathComponent)
                try? FileManager.default.removeItem(at: tempCopy)
                if (try? FileManager.default.copyItem(at: url, to: tempCopy)) != nil {
                    if let data = try? Data(contentsOf: tempCopy),
                       data.count >= 15,
                       String(decoding: data.prefix(15), as: UTF8.self) == "SQLite format 3",
                       let db = SQLiteInspector(path: tempCopy.path) {
                        formattedDoc = nil
                        inspector = db
                        tables = db.listTables()
                        if let first = tables.first {
                            sqlText = "SELECT * FROM \"\(first.name)\" LIMIT 50;"
                            runQuery()
                        }
                    } else if let data = try? Data(contentsOf: tempCopy),
                              let pretty = PlistJSONFormatter.format(data: data) {
                        inspector = nil
                        tables = []
                        queryResult = nil
                        formattedDoc = pretty
                    } else {
                        formattedDoc = "Unsupported format — open a .sqlite, .db, .plist, or .json file."
                    }
                }
            }
            .onAppear {
                if inspector == nil && formattedDoc == nil { loadSample() }
            }
        }
    }

    private func loadSample() {
        formattedDoc = nil
        if let url = SQLiteInspector.createSampleDatabase(),
           let db = SQLiteInspector(path: url.path) {
            fileName = "machlab_sample.sqlite"
            inspector = db
            tables = db.listTables()
            sqlText = "SELECT * FROM binaries LIMIT 50;"
            runQuery()
        }
    }

    private func runQuery() {
        queryResult = inspector?.query(sqlText)
    }
}

// MARK: - 5. Offline CryptoKit Vault

struct CryptoView: View {
    @State private var algorithm: CipherAlgorithm = .aesGCM
    @State private var passphrase = ""
    @State private var inputText = ""
    @State private var outputText = ""
    @State private var statusText = ""
    @State private var keyPair: (pub: String, priv: String)?

    var body: some View {
        NavigationStack {
            List {
                Section("Authenticated Encryption (HKDF-SHA256)") {
                    Picker("Cipher", selection: $algorithm) {
                        ForEach(CipherAlgorithm.allCases) { alg in
                            Text(alg.rawValue).tag(alg)
                        }
                    }
                    SecureField("Passphrase", text: $passphrase)
                        .font(.caption.monospaced())
                    TextEditor(text: $inputText)
                        .font(.caption.monospaced())
                        .frame(minHeight: 72)
                    HStack {
                        Button("Encrypt") {
                            do {
                                outputText = try CryptoEngine.encrypt(plaintext: inputText, passphrase: passphrase, algorithm: algorithm)
                                statusText = "Encrypted with \(algorithm.rawValue)"
                            } catch {
                                statusText = "Error: \(error.localizedDescription)"
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(passphrase.isEmpty || inputText.isEmpty)

                        Button("Decrypt") {
                            do {
                                outputText = try CryptoEngine.decrypt(envelope: inputText, passphrase: passphrase)
                                statusText = "Decrypted & authenticated"
                            } catch {
                                statusText = "Auth failed: \(error.localizedDescription)"
                            }
                        }
                        .buttonStyle(.bordered)
                        .disabled(passphrase.isEmpty || inputText.isEmpty)
                    }
                    if !statusText.isEmpty {
                        Text(statusText)
                            .font(.caption2.monospaced())
                            .foregroundStyle(.mint)
                    }
                    if !outputText.isEmpty {
                        Text(outputText)
                            .font(.caption2.monospaced())
                            .textSelection(.enabled)
                        Button("Copy Output") {
                            UIPasteboard.general.string = outputText
                        }
                    }
                }

                Section("Digests & HMAC-SHA256") {
                    if !inputText.isEmpty {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("SHA-256").font(.caption2.monospaced()).foregroundStyle(.secondary)
                            Text(CryptoEngine.sha256Hex(inputText)).font(.caption2.monospaced()).textSelection(.enabled)
                        }
                        if !passphrase.isEmpty {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("HMAC-SHA256 (key = passphrase)").font(.caption2.monospaced()).foregroundStyle(.secondary)
                                Text(CryptoEngine.hmacSHA256Hex(message: inputText, key: passphrase)).font(.caption2.monospaced()).textSelection(.enabled)
                            }
                        }
                    } else {
                        Text("Type text above to compute live SHA-256 and HMAC-SHA256.")
                            .font(.caption2.monospaced())
                            .foregroundStyle(.secondary)
                    }
                }

                Section("Curve25519 Ephemeral Keypair") {
                    Button("Generate Keypair") {
                        keyPair = CryptoEngine.generateCurve25519Pair()
                    }
                    if let kp = keyPair {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Public (Base64)").font(.caption2.monospaced()).foregroundStyle(.secondary)
                            Text(kp.pub).font(.caption2.monospaced()).textSelection(.enabled)
                        }
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Private (Base64)").font(.caption2.monospaced()).foregroundStyle(.secondary)
                            Text(kp.priv).font(.caption2.monospaced()).textSelection(.enabled)
                        }
                    }
                }
            }
            .navigationTitle("CryptoKit Vault")
        }
    }
}
