import Foundation
import SQLite3

struct SQLiteTableInfo: Identifiable {
    let id = UUID()
    let name: String
    let rowCount: Int
    let sql: String
}

struct SQLiteQueryResult {
    let columns: [String]
    let rows: [[String]]
    let error: String?
}

final class SQLiteInspector {
    private var db: OpaquePointer?
    let filePath: String

    init?(path: String) {
        self.filePath = path
        var handle: OpaquePointer?
        if sqlite3_open_v2(path, &handle, SQLITE_OPEN_READONLY, nil) == SQLITE_OK {
            self.db = handle
        } else {
            if let handle { sqlite3_close(handle) }
            return nil
        }
    }

    deinit {
        if let db { sqlite3_close(db) }
    }

    func listTables() -> [SQLiteTableInfo] {
        let res = query("SELECT name, COALESCE(sql, '') FROM sqlite_master WHERE type='table' ORDER BY name;")
        guard res.error == nil else { return [] }
        return res.rows.compactMap { row -> SQLiteTableInfo? in
            guard row.count >= 2 else { return nil }
            let name = row[0]
            let escaped = name.replacingOccurrences(of: "\"", with: "\"\"")
            let countRes = query("SELECT COUNT(*) FROM \"\(escaped)\";")
            let count = Int(countRes.rows.first?.first ?? "0") ?? 0
            return SQLiteTableInfo(name: name, rowCount: count, sql: row[1])
        }
    }

    func query(_ sql: String, maxRows: Int = 200) -> SQLiteQueryResult {
        guard let db else {
            return SQLiteQueryResult(columns: [], rows: [], error: "Database closed")
        }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
            let msg = String(cString: sqlite3_errmsg(db))
            return SQLiteQueryResult(columns: [], rows: [], error: msg)
        }
        defer { sqlite3_finalize(stmt) }

        let colCount = Int(sqlite3_column_count(stmt))
        var columns: [String] = []
        for i in 0..<colCount {
            if let cName = sqlite3_column_name(stmt, Int32(i)) {
                columns.append(String(cString: cName))
            } else {
                columns.append("col_\(i)")
            }
        }

        var rows: [[String]] = []
        while sqlite3_step(stmt) == SQLITE_ROW && rows.count < maxRows {
            var row: [String] = []
            for i in 0..<colCount {
                let type = sqlite3_column_type(stmt, Int32(i))
                switch type {
                case SQLITE_NULL:
                    row.append("NULL")
                case SQLITE_INTEGER:
                    row.append("\(sqlite3_column_int64(stmt, Int32(i)))")
                case SQLITE_FLOAT:
                    row.append(String(format: "%.6g", sqlite3_column_double(stmt, Int32(i))))
                case SQLITE_BLOB:
                    let len = sqlite3_column_bytes(stmt, Int32(i))
                    row.append("<BLOB \(len)B>")
                default:
                    if let txt = sqlite3_column_text(stmt, Int32(i)) {
                        row.append(String(cString: txt))
                    } else {
                        row.append("")
                    }
                }
            }
            rows.append(row)
        }

        return SQLiteQueryResult(columns: columns, rows: rows, error: nil)
    }

    static func createSampleDatabase() -> URL? {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("machlab_sample.sqlite")
        try? FileManager.default.removeItem(at: url)
        var handle: OpaquePointer?
        guard sqlite3_open(url.path, &handle) == SQLITE_OK, let db = handle else { return nil }
        defer { sqlite3_close(db) }
        let setup = """
        CREATE TABLE binaries (id INTEGER PRIMARY KEY, name TEXT, arch TEXT, entropy REAL);
        INSERT INTO binaries VALUES (1, 'MachLab', 'arm64', 5.84);
        INSERT INTO binaries VALUES (2, 'dyld_shared_cache', 'arm64e', 6.41);
        INSERT INTO binaries VALUES (3, 'libSystem.B.dylib', 'arm64e', 5.12);
        CREATE TABLE notes (id INTEGER PRIMARY KEY, tag TEXT, body TEXT);
        INSERT INTO notes VALUES (1, 'local', '100% offline SQLite3 C API running inside iOS sandbox');
        INSERT INTO notes VALUES (2, 'tip', 'Import any .sqlite, .db, .plist, or .json from Files');
        """
        sqlite3_exec(db, setup, nil, nil, nil)
        return url
    }
}

enum PlistJSONFormatter {
    static func format(data: Data) -> String? {
        if let jsonObj = try? JSONSerialization.jsonObject(with: data),
           let pretty = try? JSONSerialization.data(withJSONObject: jsonObj, options: [.prettyPrinted, .sortedKeys]),
           let str = String(data: pretty, encoding: .utf8) {
            return str
        }
        var format = PropertyListSerialization.PropertyListFormat.xml
        if let plistObj = try? PropertyListSerialization.propertyList(from: data, options: [], format: &format) {
            if JSONSerialization.isValidJSONObject(plistObj),
               let pretty = try? JSONSerialization.data(withJSONObject: plistObj, options: [.prettyPrinted, .sortedKeys]),
               let str = String(data: pretty, encoding: .utf8) {
                return str
            }
            return String(describing: plistObj)
        }
        return nil
    }
}
