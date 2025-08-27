import SwiftUI
import UniformTypeIdentifiers
import AudioToolbox
import UIKit
// import VisionKit   // for camera scanning - temporarily disabled
// import AVFoundation // for camera permissions - temporarily disabled

// MARK: - Data Model

struct AssetRecord: Identifiable, Hashable {
    let id: UUID
    var fields: [String: String]
    
    init(fields: [String: String]) {
        self.id = UUID()
        self.fields = fields
    }

    var serviceTag: String { fields["Service Tag"] ?? "" }
    var serialNumber: String { fields["Serial Number"] ?? "" }
    var startDateString: String { fields["Start Date"] ?? "" }
    var wsmAssetID: String { fields["WSM Asset ID"] ?? "" }

    var startDate: Date? {
        let f = DateFormatter()
        f.locale = .init(identifier: "en_US_POSIX")
        f.dateFormat = "dd-MMM-yyyy"
        return f.date(from: startDateString)
    }
    var endDate36: Date? {
        startDate.flatMap { Calendar.current.date(byAdding: .month, value: 36, to: $0) }
    }
    var statusText: String {
        guard let end = endDate36 else { return "Unknown" }
        return Date() < end ? "Before 36 months" : "After 36 months"
    }
}

// MARK: - Maintenance Log Data Model

struct MaintenanceLog: Identifiable, Hashable, Codable {
    let id: UUID
    let ticketNumber: String  // Auto-generated ticket number
    let wsmAssetID: String  // Using WSM Asset ID as the primary identifier
    var serviceTag: String
    var maintenanceType: MaintenanceType
    var description: String
    var performedBy: String
    var performedDate: Date
    var nextMaintenanceDate: Date?
    var cost: Double?
    var notes: String
    var status: MaintenanceStatus
    var createdAt: Date
    var updatedAt: Date
    
    init(ticketNumber: String, wsmAssetID: String, serviceTag: String, maintenanceType: MaintenanceType, description: String, performedBy: String, performedDate: Date, nextMaintenanceDate: Date? = nil, cost: Double? = nil, notes: String = "", status: MaintenanceStatus = .completed) {
        self.id = UUID()
        self.ticketNumber = ticketNumber
        self.wsmAssetID = wsmAssetID
        self.serviceTag = serviceTag
        self.maintenanceType = maintenanceType
        self.description = description
        self.performedBy = performedBy
        self.performedDate = performedDate
        self.nextMaintenanceDate = nextMaintenanceDate
        self.cost = cost
        self.notes = notes
        self.status = status
        self.createdAt = Date()
        self.updatedAt = Date()
    }
}

enum MaintenanceType: String, CaseIterable, Identifiable, Codable {
    case preventive = "Preventive"
    case corrective = "Corrective"
    case inspection = "Inspection"
    case calibration = "Calibration"
    case repair = "Repair"
    case replacement = "Replacement"
    case upgrade = "Upgrade"
    case other = "Other"
    
    var id: String { rawValue }
    
    var icon: String {
        switch self {
        case .preventive: return "wrench.and.screwdriver"
        case .corrective: return "exclamationmark.triangle"
        case .inspection: return "magnifyingglass"
        case .calibration: return "gauge"
        case .repair: return "hammer"
        case .replacement: return "arrow.triangle.2.circlepath"
        case .upgrade: return "arrow.up.circle"
        case .other: return "ellipsis.circle"
        }
    }
    
    var shortPrefix: String {
        switch self {
        case .preventive: return "PRE"
        case .corrective: return "COR"
        case .inspection: return "INS"
        case .calibration: return "CAL"
        case .repair: return "REP"
        case .replacement: return "REP"
        case .upgrade: return "UPG"
        case .other: return "OTH"
        }
    }
}

enum MaintenanceStatus: String, CaseIterable, Identifiable, Codable {
    case scheduled = "Scheduled"
    case inProgress = "In Progress"
    case completed = "Completed"
    case cancelled = "Cancelled"
    case overdue = "Overdue"
    
    var id: String { rawValue }
    
    var color: Color {
        switch self {
        case .scheduled: return .blue
        case .inProgress: return .orange
        case .completed: return .green
        case .cancelled: return .red
        case .overdue: return .red
        }
    }
}

// MARK: - Maintenance Log Manager

final class MaintenanceLogManager: ObservableObject {
    @Published var maintenanceLogs: [MaintenanceLog] = []
    
    // File locations
    var jsonURL: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        return docs.appendingPathComponent("MaintenanceLog.json")
    }
    
    // MARK: - Ticket Number Generation
    
    private func generateTicketNumber(for maintenanceType: MaintenanceType) -> String {
        let calendar = Calendar.current
        let currentYear = calendar.component(.year, from: Date())
        
        // Get count of maintenance logs for this type in current year
        let yearLogs = maintenanceLogs.filter { log in
            calendar.component(.year, from: log.createdAt) == currentYear &&
            log.maintenanceType == maintenanceType
        }
        
        let sequenceNumber = yearLogs.count + 1
        
        // Format: MT-{YYYY}-{Type}-{Sequence}
        let typePrefix = maintenanceType.shortPrefix
        return String(format: "MT-%04d-%@-%03d", currentYear, typePrefix, sequenceNumber)
    }
    
    private func generateTicketNumber(for assetType: String) -> String {
        let calendar = Calendar.current
        let currentYear = calendar.component(.year, from: Date())
        
        // Get count of maintenance logs for this asset type in current year
        let yearLogs = maintenanceLogs.filter { log in
            calendar.component(.year, from: log.createdAt) == currentYear
        }
        
        let sequenceNumber = yearLogs.count + 1
        
        // Format: MT-{YYYY}-{AssetType}-{Sequence}
        let assetTypePrefix = String(assetType.uppercased().prefix(3))
        return String(format: "MT-%04d-%@-%03d", currentYear, assetTypePrefix, sequenceNumber)
    }
    
    init() {
        // Initialize with empty array, load from cache asynchronously
        maintenanceLogs = []
        Task {
            await loadFromCacheAsync()
        }
    }
    
    // MARK: - CRUD Operations
    
    func addMaintenanceLog(_ log: MaintenanceLog) {
        maintenanceLogs.append(log)
        saveToCache()
    }
    
    func addMaintenanceLog(wsmAssetID: String, serviceTag: String, maintenanceType: MaintenanceType, description: String, performedBy: String, performedDate: Date, nextMaintenanceDate: Date? = nil, cost: Double? = nil, notes: String = "", status: MaintenanceStatus = .completed) {
        let ticketNumber = generateTicketNumber(for: maintenanceType)
        let log = MaintenanceLog(
            ticketNumber: ticketNumber,
            wsmAssetID: wsmAssetID,
            serviceTag: serviceTag,
            maintenanceType: maintenanceType,
            description: description,
            performedBy: performedBy,
            performedDate: performedDate,
            nextMaintenanceDate: nextMaintenanceDate,
            cost: cost,
            notes: notes,
            status: status
        )
        maintenanceLogs.append(log)
        saveToCache()
        print("Successfully added maintenance log: \(ticketNumber)")
    }
    
    func updateMaintenanceLog(_ log: MaintenanceLog) {
        if let index = maintenanceLogs.firstIndex(where: { $0.id == log.id }) {
            var updatedLog = log
            updatedLog.updatedAt = Date()
            maintenanceLogs[index] = updatedLog
            saveToCache()
        }
    }
    
    func deleteMaintenanceLog(_ log: MaintenanceLog) {
        maintenanceLogs.removeAll { $0.id == log.id }
        saveToCache()
    }
    
    // MARK: - Query Operations
    
    func logsForWSMAssetID(_ wsmAssetID: String) -> [MaintenanceLog] {
        return maintenanceLogs.filter { $0.wsmAssetID == wsmAssetID }
            .sorted { $0.performedDate > $1.performedDate }
    }
    
    func logsForServiceTag(_ serviceTag: String) -> [MaintenanceLog] {
        return maintenanceLogs.filter { $0.serviceTag == serviceTag }
            .sorted { $0.performedDate > $1.performedDate }
    }
    
    func upcomingMaintenance() -> [MaintenanceLog] {
        let now = Date()
        return maintenanceLogs.filter { log in
            guard let nextDate = log.nextMaintenanceDate else { return false }
            return nextDate > now && log.status == .completed
        }
        .sorted { $0.nextMaintenanceDate! < $1.nextMaintenanceDate! }
    }
    
    func overdueMaintenance() -> [MaintenanceLog] {
        let now = Date()
        return maintenanceLogs.filter { log in
            guard let nextDate = log.nextMaintenanceDate else { return false }
            return nextDate <= now && log.status == .completed
        }
        .sorted { $0.nextMaintenanceDate! < $1.nextMaintenanceDate! }
    }
    
    func logsByType(_ type: MaintenanceType) -> [MaintenanceLog] {
        return maintenanceLogs.filter { $0.maintenanceType == type }
            .sorted { $0.performedDate > $1.performedDate }
    }
    
    func logsByStatus(_ status: MaintenanceStatus) -> [MaintenanceLog] {
        return maintenanceLogs.filter { $0.status == status }
            .sorted { $0.performedDate > $1.performedDate }
    }
    
    func logsByTicketNumber(_ ticketNumber: String) -> [MaintenanceLog] {
        return maintenanceLogs.filter { $0.ticketNumber.localizedCaseInsensitiveContains(ticketNumber) }
            .sorted { $0.performedDate > $1.performedDate }
    }
    
    // MARK: - Efficient Count Properties for UI
    
    var overdueMaintenanceCount: Int {
        let now = Date()
        // Limit filtering to prevent performance issues
        let limitedLogs = Array(maintenanceLogs.prefix(1000))
        return limitedLogs.filter { log in
            guard let nextDate = log.nextMaintenanceDate else { return false }
            return nextDate <= now && log.status == .completed
        }.count
    }
    
    var upcomingMaintenanceCount: Int {
        let now = Date()
        // Limit filtering to prevent performance issues
        let limitedLogs = Array(maintenanceLogs.prefix(1000))
        return limitedLogs.filter { log in
            guard let nextDate = log.nextMaintenanceDate else { return false }
            return nextDate > now && log.status == .completed
        }.count
    }
    
    // Safe access methods to prevent crashes
    func safeMaintenanceCount(for wsmAssetID: String) -> Int {
        guard !wsmAssetID.isEmpty else { return 0 }
        return maintenanceLogs.filter { $0.wsmAssetID == wsmAssetID }.count
    }
    
    func safeLogsForWSMAssetID(_ wsmAssetID: String) -> [MaintenanceLog] {
        guard !wsmAssetID.isEmpty else { return [] }
        return maintenanceLogs.filter { $0.wsmAssetID == wsmAssetID }
            .sorted { $0.performedDate > $1.performedDate }
    }
    
    // MARK: - Statistics
    
    func totalMaintenanceCost(for wsmAssetID: String? = nil) -> Double {
        let logs = wsmAssetID != nil ? logsForWSMAssetID(wsmAssetID!) : maintenanceLogs
        return logs.compactMap { $0.cost }.reduce(0, +)
    }
    
    func maintenanceCount(for wsmAssetID: String? = nil) -> Int {
        let logs = wsmAssetID != nil ? logsForWSMAssetID(wsmAssetID!) : maintenanceLogs
        return logs.count
    }
    
    // MARK: - Persistence
    
    private func loadFromCache() {
        guard FileManager.default.fileExists(atPath: jsonURL.path) else { return }
        do {
            let data = try Data(contentsOf: jsonURL)
            let logs = try JSONDecoder().decode([MaintenanceLog].self, from: data)
            self.maintenanceLogs = logs
        } catch {
            print("Failed to load maintenance logs:", error.localizedDescription)
            // Clear corrupted cache and start fresh
            try? FileManager.default.removeItem(at: jsonURL)
            self.maintenanceLogs = []
        }
    }
    
    @MainActor
    private func loadFromCacheAsync() {
        guard FileManager.default.fileExists(atPath: jsonURL.path) else { 
            print("No maintenance log cache found, starting fresh")
            return 
        }
        
        do {
            let data = try Data(contentsOf: jsonURL)
            let logs = try JSONDecoder().decode([MaintenanceLog].self, from: data)
            self.maintenanceLogs = logs
            print("Successfully loaded \(logs.count) maintenance logs from cache")
        } catch {
            print("Failed to load maintenance logs from cache:", error.localizedDescription)
            // Clear corrupted cache and start fresh
            try? FileManager.default.removeItem(at: jsonURL)
            self.maintenanceLogs = []
            print("Cleared corrupted cache, starting with empty maintenance logs")
        }
    }
    
    private func saveToCache() {
        do {
            let data = try JSONEncoder().encode(maintenanceLogs)
            try data.write(to: jsonURL, options: .atomic)
        } catch {
            print("Failed to save maintenance logs:", error.localizedDescription)
        }
    }
    
    // MARK: - Export/Import
    
    func exportToCSV() -> String {
        var csv = "sep=;\n"
        csv += "Ticket Number;WSM Asset ID;Service Tag;Maintenance Type;Description;Performed By;Performed Date;Next Maintenance Date;Cost;Notes;Status;Created At;Updated At\n"
        
        for log in maintenanceLogs {
            let row = [
                log.ticketNumber,
                log.wsmAssetID,
                log.serviceTag,
                log.maintenanceType.rawValue,
                log.description,
                log.performedBy,
                dateFormatter.string(from: log.performedDate),
                log.nextMaintenanceDate.map { dateFormatter.string(from: $0) } ?? "",
                log.cost.map { String($0) } ?? "",
                log.notes,
                log.status.rawValue,
                dateFormatter.string(from: log.createdAt),
                dateFormatter.string(from: log.updatedAt)
            ]
            csv += row.map { escape($0) }.joined(separator: ";") + "\n"
        }
        
        return csv
    }
    
    private let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        return formatter
    }()
    
    private func escape(_ s: String) -> String {
        let needs = s.contains(";") || s.contains("\"") || s.contains("\n")
        var v = s.replacingOccurrences(of: "\"", with: "\"\"")
        if needs { v = "\"\(v)\"" }
        return v
    }
}

// MARK: - CSV Manager with JSON cache + Merge

final class CSVManager: ObservableObject {
    // Column used for lookups/scans:
    let searchColumn = "Service Tag"

    @Published var headers: [String] = []
    @Published var rows: [[String: String]] = []
    
    // Reference to maintenance log manager for integrated functionality
    weak var maintenanceLogManager: MaintenanceLogManager?

    // Columns we add if missing:
    let extraColumns = [
        "Box Location", "Monitor Location",
        "Stand Base ID", "Stand Neck ID",
        "Packed and Ready",
        "Item Type",
        "Shipping Label Prepared",
        "Tracking Number",
        "Carrier Name",
        "Ship Date",
        "Shipped",
        "Shipped At",
        "Box Tag",
        "Serial Number",
        "WSM Asset ID"
    ]

    // File locations
    var csvURL: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        return docs.appendingPathComponent("Asset Report.csv")
    }
    var jsonURL: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        return docs.appendingPathComponent("Asset Report.json")
    }

    func ensurePresent() -> Bool { FileManager.default.fileExists(atPath: csvURL.path) }

    // Copy into Documents and parse
    func importCSV(from url: URL) throws {
        if FileManager.default.fileExists(atPath: csvURL.path) {
            try FileManager.default.removeItem(at: csvURL)
        }
        try FileManager.default.copyItem(at: url, to: csvURL)
        try load()
    }

    // Parse CSV (semicolon; supports "sep=;")
    func load() throws {
        let data = try Data(contentsOf: csvURL)
        guard var text = String(data: data, encoding: .utf8) else {
            throw NSError(domain: "CSV", code: 1, userInfo: [NSLocalizedDescriptionKey: "Invalid encoding"])
        }
        if text.hasPrefix("sep="), let r = text.range(of: "\n") { text = String(text[r.upperBound...]) }

        var lines = text.split(whereSeparator: \.isNewline).map { String($0) }
        guard !lines.isEmpty else { headers = []; rows = []; saveCache(); return }

        let headerLine = lines.removeFirst()
        headers = headerLine.split(separator: ";", omittingEmptySubsequences: false)
            .map { String($0).trimmingCharacters(in: .whitespaces) }

        for col in extraColumns where !headers.contains(col) { headers.append(col) }

        var parsed: [[String: String]] = []
        // Limit parsing to prevent memory issues with very large files
        let maxLines = min(lines.count, 10000) // Limit to 10,000 rows
        for (index, line) in lines.enumerated() {
            if index >= maxLines { break }
            let cols = splitSemicolonCSVLine(line)
            var dict: [String: String] = [:]
            for (i, h) in headers.enumerated() { dict[h] = i < cols.count ? cols[i] : "" }
            parsed.append(dict)
        }
        rows = parsed
        saveCache()
        
        if lines.count > maxLines {
            print("Warning: CSV file truncated to \(maxLines) rows for performance")
        }
    }

    // Save CSV + JSON cache
    func save() throws {
        guard !headers.isEmpty else { return }
        var out = "sep=;\n"
        out += headers.joined(separator: ";") + "\n"
        for r in rows {
            out += headers.map { escape(r[$0] ?? "") }.joined(separator: ";") + "\n"
        }
        try out.data(using: .utf8)?.write(to: csvURL, options: .atomic)
        saveCache()
    }

    // JSON cache: fast load
    func loadFromCacheIfPresent() -> Bool {
        guard FileManager.default.fileExists(atPath: jsonURL.path) else { return false }
        do {
            let data = try Data(contentsOf: jsonURL)
            let payload = try JSONSerialization.jsonObject(with: data) as? [String: Any]
            self.headers = (payload?["headers"] as? [String]) ?? []
            self.rows = (payload?["rows"] as? [[String: String]]) ?? []
            return !headers.isEmpty
        } catch {
            print("Cache load failed:", error.localizedDescription)
            // Clear corrupted cache
            try? FileManager.default.removeItem(at: jsonURL)
            return false
        }
    }
    func saveCache() {
        let obj: [String: Any] = ["headers": headers, "rows": rows]
        do {
            let data = try JSONSerialization.data(withJSONObject: obj, options: [])
            try data.write(to: jsonURL, options: .atomic)
        } catch { print("Cache save failed:", error.localizedDescription) }
    }

    // Lookup by Service Tag
    func record(forScanned value: String) -> AssetRecord? {
        let needle = value.trimmingCharacters(in: .whitespacesAndNewlines)
        for r in rows {
            if (r[searchColumn]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "") == needle {
                return AssetRecord(fields: r)
            }
        }
        return nil
    }

    // Upsert using Service Tag
    func upsert(_ record: AssetRecord) {
        guard let key = record.fields[searchColumn], !key.isEmpty else { return }
        if let i = rows.firstIndex(where: { ($0[searchColumn] ?? "") == key }) {
            rows[i] = record.fields
        } else {
            rows.append(record.fields)
        }
    }

    // Merge import: fill only empty fields; optionally add Service Tag from fallback column
    func mergeFromCSV(at url: URL, fallbackTagColumn: String?, allowAddTag: Bool) throws -> (updated: Int, added: Int, skippedNoKey: Int) {
        let data = try Data(contentsOf: url)
        guard var text = String(data: data, encoding: .utf8) else {
            throw NSError(domain: "CSV", code: 2, userInfo: [NSLocalizedDescriptionKey: "Import file encoding not UTF-8"])
        }
        if text.hasPrefix("sep="), let r = text.range(of: "\n") { text = String(text[r.upperBound...]) }
        var lines = text.split(whereSeparator: \.isNewline).map { String($0) }
        guard !lines.isEmpty else { return (0,0,0) }

        let importHeader = lines.removeFirst().split(separator: ";", omittingEmptySubsequences: false)
            .map { String($0).trimmingCharacters(in: .whitespaces) }

        for h in importHeader where !headers.contains(h) && !extraColumns.contains(h) {
            headers.append(h)
        }
        for add in extraColumns where !headers.contains(add) { headers.append(add) }

        var index: [String: Int] = [:]
        for (i, row) in rows.enumerated() {
            if let key = row[searchColumn], !key.trimmingCharacters(in: .whitespaces).isEmpty {
                index[key.trimmingCharacters(in: .whitespaces)] = i
            }
        }

        var updated = 0, added = 0, skippedNoKey = 0

        func rowFromLine(_ line: String) -> [String: String] {
            let cols = splitSemicolonCSVLine(line)
            var dict: [String: String] = [:]
            for (i, h) in importHeader.enumerated() { dict[h] = i < cols.count ? cols[i] : "" }
            for h in headers where dict[h] == nil { dict[h] = "" }
            return dict
        }

        for line in lines {
            var incoming = rowFromLine(line)

            var key = (incoming[searchColumn] ?? "").trimmingCharacters(in: .whitespaces)
            if key.isEmpty, allowAddTag, let fb = fallbackTagColumn, !fb.isEmpty {
                let fbVal = (incoming[fb] ?? "").trimmingCharacters(in: .whitespaces)
                if !fbVal.isEmpty { incoming[searchColumn] = fbVal; key = fbVal }
            }
            guard !key.isEmpty else { skippedNoKey += 1; continue }

            if let idx = index[key] {
                var base = rows[idx]; var changed = false
                for h in headers {
                    let cur = (base[h] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    let new = (incoming[h] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    if cur.isEmpty, !new.isEmpty { base[h] = new; changed = true }
                }
                if changed { rows[idx] = base; updated += 1 }
            } else {
                rows.append(incoming)
                index[key] = rows.count - 1
                added += 1
            }
        }

        try save()
        return (updated, added, skippedNoKey)
    }

    // --- Service Tag & Asset ID helpers ---
    
    func hasServiceTag(_ tag: String, excluding excludeTag: String? = nil) -> Bool {
        let needle = tag.trimmingCharacters(in: .whitespacesAndNewlines)
        for r in rows {
            let existing = r[searchColumn]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if existing == needle && (excludeTag == nil || existing != excludeTag) {
                return true
            }
        }
        return false
    }
    
    func replaceServiceTag(old oldTag: String, new newTag: String, with fields: [String: String]) -> Bool {
        let oldNeedle = oldTag.trimmingCharacters(in: .whitespacesAndNewlines)
        let newValue = newTag.trimmingCharacters(in: .whitespacesAndNewlines)
        
        if let i = rows.firstIndex(where: { ($0[searchColumn] ?? "").trimmingCharacters(in: .whitespacesAndNewlines) == oldNeedle }) {
            var updatedRow = rows[i]
            updatedRow[searchColumn] = newValue
            // Merge in any additional fields provided
            for (key, value) in fields where !value.isEmpty {
                updatedRow[key] = value
            }
            rows[i] = updatedRow
            return true
        }
        return false
    }
    
    func records(withAssetID assetID: String, excludingServiceTag: String? = nil) -> [AssetRecord] {
        let needle = assetID.trimmingCharacters(in: .whitespacesAndNewlines)
        var results: [AssetRecord] = []
        
        for r in rows {
            let serviceTag = r[searchColumn]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let assetIDValue = r["Asset ID"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            
            if assetIDValue == needle && (excludingServiceTag == nil || serviceTag != excludingServiceTag) {
                results.append(AssetRecord(fields: r))
            }
        }
        return results
    }
    
    // Replace existing record and optionally delete duplicates
    func replaceRecord(_ record: AssetRecord, deleteDuplicates: Bool = false) -> (replaced: Bool, duplicatesDeleted: Int) {
        guard let key = record.fields[searchColumn], !key.isEmpty else { 
            return (false, 0) 
        }
        
        var duplicatesDeleted = 0
        
        if deleteDuplicates {
            // Find and remove duplicates with same Asset ID
            let assetID = record.fields["Asset ID"] ?? ""
            if !assetID.isEmpty {
                let duplicates = records(withAssetID: assetID, excludingServiceTag: key)
                for duplicate in duplicates {
                    if let index = rows.firstIndex(where: { 
                        ($0[searchColumn] ?? "") == duplicate.serviceTag 
                    }) {
                        rows.remove(at: index)
                        duplicatesDeleted += 1
                    }
                }
            }
        }
        
        // Replace the existing record
        if let index = rows.firstIndex(where: { ($0[searchColumn] ?? "") == key }) {
            rows[index] = record.fields
            return (true, duplicatesDeleted)
        } else {
            // If not found, add as new
            rows.append(record.fields)
            return (true, duplicatesDeleted)
        }
    }
    
    // Get maintenance information for an asset
    func maintenanceInfo(for asset: AssetRecord) -> (count: Int, upcoming: Int, overdue: Int, totalCost: Double) {
        guard let maintenanceManager = maintenanceLogManager else {
            return (0, 0, 0, 0.0)
        }
        
        let wsmAssetID = asset.wsmAssetID
        let count = maintenanceManager.safeMaintenanceCount(for: wsmAssetID)
        let upcoming = maintenanceManager.upcomingMaintenance().filter { $0.wsmAssetID == wsmAssetID }.count
        let overdue = maintenanceManager.overdueMaintenance().filter { $0.wsmAssetID == wsmAssetID }.count
        let totalCost = maintenanceManager.totalMaintenanceCost(for: wsmAssetID)
        
        return (count, upcoming, overdue, totalCost)
    }
    
    // CSV helpers
    private func escape(_ s: String) -> String {
        let needs = s.contains(";") || s.contains("\"") || s.contains("\n")
        var v = s.replacingOccurrences(of: "\"", with: "\"\"")
        if needs { v = "\"\(v)\"" }
        return v
    }
    private func splitSemicolonCSVLine(_ line: String) -> [String] {
        var res: [String] = [], cur = ""
        var quoted = false
        for ch in line {
            if ch == "\"" { quoted.toggle(); cur.append(ch) }
            else if ch == ";" && !quoted { res.append(unquote(cur)); cur = "" }
            else { cur.append(ch) }
        }
        res.append(unquote(cur))
        return res
    }
    private func unquote(_ s: String) -> String {
        var v = s
        if v.hasPrefix("\""), v.hasSuffix("\""), v.count >= 2 {
            v.removeFirst(); v.removeLast()
            v = v.replacingOccurrences(of: "\"\"", with: "\"")
        }
        return v
    }
}

// MARK: - App (Tabs)

@main
struct ScanAssetsHIDApp: App {
    @StateObject private var csv = CSVManager()
    @StateObject private var maintenanceLog = MaintenanceLogManager()
    @State private var needsImport = false
    @State private var isLoading = true

    var body: some Scene {
        WindowGroup {
            Group {
                if isLoading {
                    VStack(spacing: 20) {
                        ProgressView("Loading Assets...")
                            .scaleEffect(1.2)
                        Text("Please wait while we load your data")
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(.systemBackground))
                } else {
                    TabView {
                        ScanTab()
                            .tabItem { Label("Scan", systemImage: "barcode.viewfinder") }

                        DataTab()
                            .tabItem { Label("Data", systemImage: "list.bullet.rectangle") }

                        MaintenanceLogTab()
                            .tabItem { 
                                Label("Maintenance", systemImage: "wrench.and.screwdriver")
                            }
                            .badge(maintenanceLog.overdueMaintenanceCount > 0 ? maintenanceLog.overdueMaintenanceCount : 0)

                        // CameraTestView()
                        //     .tabItem { Label("Test", systemImage: "camera.metering.matrix") }

                        ImportExportTab()
                            .tabItem { Label("Import/Export", systemImage: "arrow.up.arrow.down.square") }
                    }
                    .environmentObject(csv)
                    .environmentObject(maintenanceLog)
                }
            }
            .task {
                // Set up the connection between managers (only once)
                csv.maintenanceLogManager = maintenanceLog
                
                // Load data asynchronously to prevent UI blocking (only once)
                // Add timeout to prevent hanging
                let timeoutTask = Task {
                    try await Task.sleep(nanoseconds: 10_000_000_000) // 10 seconds
                    await MainActor.run { 
                        isLoading = false
                        print("Loading timeout reached")
                    }
                }
                
                print("Starting data loading...")
                
                // Load CSV data
                if !csv.loadFromCacheIfPresent() {
                    print("CSV cache not found, checking for CSV file...")
                    if csv.ensurePresent() { 
                        print("CSV file found, loading...")
                        try? csv.load()
                    } else { 
                        print("No CSV file found, showing import sheet")
                        await MainActor.run { needsImport = true }
                    }
                } else {
                    print("CSV data loaded from cache")
                }
                
                // Wait a moment for maintenance logs to load
                try? await Task.sleep(nanoseconds: 1_000_000_000) // 1 second
                
                timeoutTask.cancel()
                await MainActor.run { 
                    isLoading = false
                    print("Data loading completed")
                }
                
                // Pre-calculate some values to improve tab switching performance
                _ = maintenanceLog.upcomingMaintenanceCount
                _ = maintenanceLog.overdueMaintenanceCount
            }
            .sheet(isPresented: $needsImport) {
                CSVImportSheet(isPresented: $needsImport)
                    .environmentObject(csv)
                    .environmentObject(maintenanceLog)
            }
        }
    }
}

// MARK: - Scan Tab (HID / Camera / Manual)

enum ScanInputMode: String, CaseIterable, Identifiable { case hid = "HID", manual = "Manual"; var id: String { rawValue } }

struct ScanHistoryItem: Identifiable, Hashable {
    let id: UUID
    let serviceTag: String
    let wsmID: String
    let productName: String
    let timestamp: Date
    let maintenanceCount: Int
    
    init(record: AssetRecord, maintenanceCount: Int = 0) {
        self.id = UUID()
        self.serviceTag = record.serviceTag
        self.wsmID = record.fields["WSM Asset ID"] ?? ""
        self.productName = record.fields["Asset Description"] ?? ""
        self.timestamp = Date()
        self.maintenanceCount = maintenanceCount
    }
}

struct ScanTab: View {
    @EnvironmentObject var csv: CSVManager
    @EnvironmentObject var maintenanceLog: MaintenanceLogManager

    @State private var inputMode: ScanInputMode = .hid
    @State private var scannedValue = ""
    @State private var activeRecord: AssetRecord?
    @State private var showDetail = false
    @State private var message: String?

    @State private var findBoxMode = false

    // Camera scanner - temporarily disabled
    // @State private var showCameraScanner = false
    // @State private var cameraUnavailableReason: String?

    // Manual
    @State private var manualQuery = ""
    
    // Scan history
    @State private var recentScans: [ScanHistoryItem] = []

    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                Picker("Input", selection: $inputMode) {
                    ForEach(ScanInputMode.allCases) { m in Text(m.rawValue).tag(m) }
                }
                .pickerStyle(.segmented)

                if inputMode == .hid {
                    Text("HID/Keyboard Scanner Ready (Service Tag)").font(.headline)
                    HIDScanField(text: $scannedValue, onCommit: handleCommit)
                        .frame(height: 1).opacity(0.01).accessibilityHidden(true)
                    Text("Last input: \(scannedValue)")
                        .font(.footnote).foregroundStyle(.secondary)
                        .lineLimit(2).padding(.horizontal)
                    Button { HIDScanField.becomeGlobalFirstResponder() } label: {
                        Label("Focus for Scanner", systemImage: "keyboard")
                    }
                }

                // if inputMode == .camera {
                //     Text("Use the iPad camera to scan a barcode").font(.headline)
                //     if let reason = cameraUnavailableReason {
                //         Text(reason).foregroundStyle(.red).font(.footnote)
                //     }
                //     HStack {
                //         Button { startCameraScan() } label: {
                //             Label("Open Camera Scanner", systemImage: "camera.viewfinder")
                //     }
                //         .buttonStyle(.borderedProminent)
                //         Button { showCameraScanner = false } label: {
                //             Label("Close", systemImage: "xmark")
                //     }
                //         .disabled(!showCameraScanner)
                //     }
                // }

                if inputMode == .manual {
                    Text("Manual Entry (Service Tag)").font(.headline)
                    HStack(spacing: 8) {
                        TextField("Enter Service Tag", text: $manualQuery)
                            .textInputAutocapitalization(.none)
                            .autocorrectionDisabled(true)
                            .textFieldStyle(.roundedBorder)
                            .onSubmit { handleCommit(manualQuery) }
                        Button { handleCommit(manualQuery) } label: {
                            Label("Search", systemImage: "magnifyingglass")
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }

                Toggle("Find Box (Item Type = Box)", isOn: $findBoxMode)
                    .padding(.top, 6)

                if let msg = message { Text(msg).foregroundStyle(.red) }
                
                // Quick Maintenance Access
                if let rec = activeRecord, !(rec.fields["WSM Asset ID"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    let wsmAssetID = rec.fields["WSM Asset ID"] ?? ""
                    let maintenanceCount = maintenanceLog.safeMaintenanceCount(for: wsmAssetID)
                    let upcomingCount = maintenanceLog.upcomingMaintenance().filter { $0.wsmAssetID == wsmAssetID }.count
                    let overdueCount = maintenanceLog.overdueMaintenance().filter { $0.wsmAssetID == wsmAssetID }.count
                    
                    VStack(spacing: 8) {
                        HStack {
                            Label("Maintenance History", systemImage: "wrench.and.screwdriver")
                                .foregroundStyle(.blue)
                            Spacer()
                            Text("\(maintenanceCount) total")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        
                        if maintenanceCount > 0 {
                            HStack(spacing: 16) {
                                if upcomingCount > 0 {
                                    Label("\(upcomingCount) upcoming", systemImage: "clock")
                                        .font(.caption)
                                        .foregroundStyle(.orange)
                                }
                                if overdueCount > 0 {
                                    Label("\(overdueCount) overdue", systemImage: "exclamationmark.triangle")
                                        .font(.caption)
                                        .foregroundStyle(.red)
                                }
                                Spacer()
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Color.blue.opacity(0.1))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                }
                
                // Recent Scans List
                if !recentScans.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Recent Scans").font(.headline)
                            Spacer()
                            Button("Clear") {
                                recentScans.removeAll()
                            }
                            .font(.caption)
                            .buttonStyle(.bordered)
                        }
                        
                        ScrollView {
                            LazyVStack(spacing: 6) {
                                ForEach(recentScans.prefix(10)) { scan in
                                    HStack {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(scan.serviceTag)
                                                .font(.headline)
                                                .lineLimit(1)
                                            Text(scan.productName)
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                            HStack(spacing: 8) {
                                                Text("WSM: \(scan.wsmID.isEmpty ? "—" : scan.wsmID)")
                                                    .font(.caption2)
                                                    .foregroundStyle(.secondary)
                                                if scan.maintenanceCount > 0 {
                                                    Label("\(scan.maintenanceCount)", systemImage: "wrench.and.screwdriver")
                                                        .font(.caption2)
                                                        .foregroundStyle(.blue)
                                                }
                                            }
                                            
                                            // Show latest maintenance ticket if available
                                            if !scan.wsmID.isEmpty {
                                                let latestTicket = maintenanceLog.safeLogsForWSMAssetID(scan.wsmID).first?.ticketNumber
                                                if let ticket = latestTicket {
                                                    Text("Latest: \(ticket)")
                                                        .font(.caption2)
                                                        .foregroundStyle(.orange)
                                                }
                                            }
                                        }
                                        
                                        Spacer()
                                        
                                        VStack(alignment: .trailing, spacing: 2) {
                                            Text(scan.timestamp, style: .time)
                                                .font(.caption2)
                                                .foregroundStyle(.secondary)
                                            Button("View") {
                                                if let record = csv.record(forScanned: scan.serviceTag) {
                                                    activeRecord = record
                                                    showDetail = true
                                                }
                                            }
                                            .font(.caption2)
                                            .buttonStyle(.bordered)
                                        }
                                    }
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 6)
                                    .background(Color(.secondarySystemBackground))
                                    .clipShape(RoundedRectangle(cornerRadius: 8))
                                }
                            }
                        }
                        .frame(maxHeight: 200)
                    }
                    .padding(.top, 8)
                }

                Spacer()
            }
            .padding()
            .navigationTitle("Scan")
            .onAppear { if inputMode == .hid { HIDScanField.becomeGlobalFirstResponder() } }
            .onChange(of: inputMode) { oldValue, newValue in
                message = nil; scannedValue = ""
                if newValue == .hid { HIDScanField.becomeGlobalFirstResponder() }
            }
            .sheet(isPresented: $showDetail, onDismiss: {
                scannedValue = ""; message = nil
                if inputMode == .hid { HIDScanField.becomeGlobalFirstResponder() }
            }) {
                if let rec = activeRecord {
                    DetailView(record: rec) { updated in
                        csv.upsert(updated)
                        try? csv.save()
                        AudioServicesPlaySystemSound(1113)
                        showDetail = false
                    }
                    .environmentObject(maintenanceLog)
                    .presentationDetents([.fraction(0.98)])
                    .presentationDragIndicator(.visible)
                    .presentationCornerRadius(22)
                }
            }
            // .sheet(isPresented: $showCameraScanner) {
            //     CameraScannerView { code in
            //         handleCommit(code)
            //     }
            //     .environmentObject(maintenanceLog)
            // }
        }
    }

    private func handleCommit(_ raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        scannedValue = trimmed
        guard !trimmed.isEmpty else { return }

        if let rec = csv.record(forScanned: trimmed) {
            if findBoxMode {
                let type = (rec.fields["Item Type"] ?? "").trimmingCharacters(in: .whitespaces).lowercased()
                if type == "box" {
                    message = "Box found: \(rec.serviceTag)"
                    AudioServicesPlaySystemSound(1113)
                    activeRecord = rec
                    showDetail = true
                } else {
                    message = "Scanned item is not a Box (Item Type = \(type.isEmpty ? "—" : type)). Keep scanning…"
                    AudioServicesPlaySystemSound(1057)
                }
            } else {
                activeRecord = rec
                showDetail = true
            }
            
            // Add to recent scans
            addToRecentScans(rec)
        } else {
            message = "No record found for Service Tag “\(trimmed)”."
            AudioServicesPlaySystemSound(1057)
        }
    }

    /*
    private func startCameraScan() {
        cameraUnavailableReason = nil
        print("Starting camera scan...")
        
        // Check device support
        if !DataScannerViewController.isSupported {
            let reason = "Camera scanning not supported on this device."
            print("Camera scan failed: \(reason)")
            cameraUnavailableReason = reason
            return
        }
        
        // Check camera availability
        if !DataScannerViewController.isAvailable {
            let reason = "Camera not available (restricted or in use)."
            print("Camera scan failed: \(reason)")
            cameraUnavailableReason = reason
            return
        }
        
        // Check camera permissions
        let authStatus = AVCaptureDevice.authorizationStatus(for: .video)
        print("Camera authorization status: \(authStatus.rawValue)")
        
        switch authStatus {
        case .authorized:
            print("Camera authorized, opening scanner")
            showCameraScanner = true
        case .denied, .restricted:
            let reason = "Camera access denied. Please enable camera permissions in Settings."
            print("Camera scan failed: \(reason)")
            cameraUnavailableReason = reason
        case .notDetermined:
            print("Requesting camera permission...")
            AVCaptureDevice.requestAccess(for: .video) { granted in
                DispatchQueue.main.async {
                    if granted {
                        print("Camera permission granted, opening scanner")
                        self.showCameraScanner = true
                    } else {
                        let reason = "Camera permission denied."
                        print("Camera scan failed: \(reason)")
                        self.cameraUnavailableReason = reason
                    }
                }
            }
        @unknown default:
            let reason = "Unknown camera authorization status."
            print("Camera scan failed: \(reason)")
            cameraUnavailableReason = reason
        }
    }
    */
    
    private func addToRecentScans(_ record: AssetRecord) {
        let wsmAssetID = record.fields["WSM Asset ID"] ?? ""
        let maintenanceCount = maintenanceLog.safeMaintenanceCount(for: wsmAssetID)
        let newScan = ScanHistoryItem(record: record, maintenanceCount: maintenanceCount)
        
        // Remove if already exists (to avoid duplicates)
        recentScans.removeAll { $0.serviceTag == record.serviceTag }
        
        // Add to beginning of list
        recentScans.insert(newScan, at: 0)
        
        // Keep only last 10 scans
        if recentScans.count > 10 {
            recentScans = Array(recentScans.prefix(10))
        }
    }
}

/*
struct CameraScannerView: UIViewControllerRepresentable {
    @EnvironmentObject var maintenanceLog: MaintenanceLogManager
    var onCode: (String) -> Void

    // Full set (2D + 1D). If any symbology isn’t available on older SDKs,
    // Using default barcode recognition for better compatibility


    func makeUIViewController(context: Context) -> DataScannerViewController {
        // Create scanner with comprehensive barcode support for all major formats
        let vc = DataScannerViewController(
            recognizedDataTypes: [
                .barcode(symbologies: [
                    .qr,                    // QR Codes
                    .dataMatrix,            // DataMatrix codes
                    .code128,               // Code 128 (1D)
                    .code39,                // Code 39 (1D)
                    .ean8,                  // EAN-8 (1D)
                    .ean13,                 // EAN-13 (1D)
                    .pdf417,                // PDF417 (2D)
                    .upce,                  // UPC-E (1D)
                    .aztec,                 // Aztec codes
                    .microQR,              // Micro QR codes
                    .microPDF417,          // Micro PDF417
                    .gs1DataBar,           // GS1 DataBar
                    .gs1DataBarExpanded,   // GS1 DataBar Expanded
                    .gs1DataBarLimited     // GS1 DataBar Limited
                ])
            ],
            qualityLevel: .balanced,
            recognizesMultipleItems: false,
            isHighFrameRateTrackingEnabled: true,
            isPinchToZoomEnabled: true,
            isGuidanceEnabled: true,
            isHighlightingEnabled: true
        )
        
        // Configure additional scanner settings for better performance
        vc.preferredTorchLevel = 0.0  // Start with torch off
        vc.isGuidanceEnabled = true   // Show scanning guidance
        vc.isHighlightingEnabled = true // Highlight detected codes
        
        vc.delegate = context.coordinator
        return vc
    }

    func updateUIViewController(_ uiViewController: DataScannerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let parent: CameraScannerView
        init(_ parent: CameraScannerView) { self.parent = parent }

        func dataScanner(_ dataScanner: DataScannerViewController,
                         didAdd addedItems: [RecognizedItem],
                         allItems: [RecognizedItem]) {
            print("Scanner detected \(addedItems.count) new items")
            
            guard let first = addedItems.first else { 
                print("No items in addedItems array")
                return 
            }
            
            if case .barcode(let code) = first {
                print("Barcode detected - Payload: \(code.payloadStringValue ?? "nil")")
                
                if let payload = code.payloadStringValue, !payload.isEmpty {
                    print("Successfully extracted payload: \(payload)")
                    parent.onCode(payload)
                    // Close after first successful scan
                    dataScanner.dismiss(animated: true)
                    AudioServicesPlaySystemSound(1113)
                } else {
                    print("Barcode detected but payload is empty or nil")
                    AudioServicesPlaySystemSound(1057) // Error sound
                }
            } else {
                print("Item is not a barcode: \(first)")
            }
        }
        
        func dataScanner(_ dataScanner: DataScannerViewController, 
                        didUpdate updatedItems: [RecognizedItem], 
                        allItems: [RecognizedItem]) {
            print("Scanner updated \(updatedItems.count) items")
        }
        
        func dataScanner(_ dataScanner: DataScannerViewController, 
                        didRemove removedItems: [RecognizedItem], 
                        allItems: [RecognizedItem]) {
            print("Scanner removed \(removedItems.count) items")
        }
        
        func dataScanner(_ dataScanner: DataScannerViewController, 
                        didTapOn item: RecognizedItem) {
            print("User tapped on item: \(item)")
        }

        func dataScanner(_ dataScanner: DataScannerViewController, becameUnavailableWithError error: Error) {
            print("Scanner unavailable:", error.localizedDescription)
            print("Error details:", error)
            
            // Provide more specific error information
            if let nsError = error as NSError? {
                print("Error domain: \(nsError.domain), code: \(nsError.code)")
                print("User info: \(nsError.userInfo)")
            }
        }
        
        func dataScanner(_ dataScanner: DataScannerViewController, 
                        didChangeTorchLevel torchLevel: Float) {
            print("Torch level changed to: \(torchLevel)")
        }
    }
}
*/

// MARK: - Data Tab

struct DataTab: View {
    @EnvironmentObject var csv: CSVManager
    @EnvironmentObject var maintenanceLog: MaintenanceLogManager
    @State private var query: String = ""
    @State private var selected: AssetRecord?
    @State private var showDetail = false
    @State private var filteredRecords: [AssetRecord] = []
    @State private var searchTask: Task<Void, Never>?
    
    private func updateFilteredRecords() {
        // Cancel any pending search task
        searchTask?.cancel()
        
        // Debounce the search to prevent excessive filtering
        searchTask = Task {
            try? await Task.sleep(nanoseconds: 300_000_000) // 300ms delay
            if !Task.isCancelled {
                await MainActor.run {
                    performFiltering()
                }
            }
        }
    }
    
    private func performFiltering() {
        guard !query.isEmpty else { 
            // Limit initial display to prevent performance issues
            let limitedRows = Array(csv.rows.prefix(100))
            filteredRecords = limitedRows.map { AssetRecord(fields: $0) }
            return
        }
        let q = query.lowercased()
        filteredRecords = csv.rows.compactMap { row in
            let hit = row.contains { key, val in
                key.lowercased().contains(q) || val.lowercased().contains(q)
            }
            return hit ? AssetRecord(fields: row) : nil
        }
    }

    var body: some View {
        NavigationStack {
            List(filteredRecords) { rec in
                Button {
                    selected = rec; showDetail = true
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(rec.serviceTag.isEmpty ? "(no tag)" : rec.serviceTag).font(.headline)
                            Spacer()
                            Text(rec.statusText)
                                .font(.caption)
                                .foregroundStyle(rec.statusText.contains("Before") ? .green : .red)
                        }
                        Text(rec.fields["Asset Description"] ?? "")
                            .font(.subheadline).lineLimit(2)
                        HStack(spacing: 12) {
                            if let it = rec.fields["Item Type"], !it.isEmpty {
                                Label(it, systemImage: it == "Monitor" ? "display" : "shippingbox").font(.caption)
                            }
                            if let loc = rec.fields["Box Location"], !loc.isEmpty {
                                Label("Box: \(loc)", systemImage: "mappin.and.ellipse").font(.caption)
                            }
                            if let mloc = rec.fields["Monitor Location"], !mloc.isEmpty {
                                Label("Monitor: \(mloc)", systemImage: "mappin.circle").font(.caption)
                            }
                            if (rec.fields["Packed and Ready"] ?? "").lowercased().trimmingCharacters(in: .whitespaces) == "yes" {
                                Label("Ready", systemImage: "checkmark.seal").font(.caption)
                            }
                            if (rec.fields["Shipped"] ?? "").lowercased().trimmingCharacters(in: .whitespaces) == "yes" {
                                Label("Shipped", systemImage: "paperplane.circle").font(.caption)
                            }
                            
                            // Maintenance indicator
                            let wsmAssetID = rec.fields["WSM Asset ID"] ?? ""
                            if !wsmAssetID.isEmpty {
                                let maintenanceCount = maintenanceLog.safeMaintenanceCount(for: wsmAssetID)
                                if maintenanceCount > 0 {
                                    Label("\(maintenanceCount) maintenance", systemImage: "wrench.and.screwdriver").font(.caption)
                                        .foregroundStyle(.blue)
                                }
                            }
                        }.foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("Data")
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search all columns")
            .onChange(of: query) { _, _ in
                updateFilteredRecords()
            }
            .onAppear {
                updateFilteredRecords()
            }
            .onDisappear {
                searchTask?.cancel()
                searchTask = nil
            }
            .task {
                // Pre-load initial data to improve performance
                if filteredRecords.isEmpty {
                    updateFilteredRecords()
                }
            }
            .overlay(
                Group {
                    if query.isEmpty && csv.rows.count > 100 {
                        VStack {
                            Spacer()
                            Text("Showing first 100 of \(csv.rows.count) records. Use search to find specific items.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .padding()
                                .background(.ultraThinMaterial)
                                .cornerRadius(8)
                                .padding(.bottom, 20)
                        }
                    }
                }
            )
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { try? csv.load() } label: { Image(systemName: "arrow.clockwise") }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    ShareLink(item: csv.csvURL, preview: SharePreview("Asset Report.csv"))
                }
            }
            .sheet(isPresented: $showDetail, onDismiss: { try? csv.save() }) {
                if let rec = selected {
                    DetailView(record: rec) { updated in
                        csv.upsert(updated)
                        try? csv.save()
                        showDetail = false
                    }
                    .environmentObject(maintenanceLog)
                    .presentationDetents([.fraction(0.98)])
                    .presentationDragIndicator(.visible)
                    .presentationCornerRadius(22)
                }
            }
        }
    }
}

// MARK: - Maintenance Log Tab

struct MaintenanceLogTab: View {
    @EnvironmentObject var csv: CSVManager
    @EnvironmentObject var maintenanceLog: MaintenanceLogManager
    @State private var searchQuery = ""
    @State private var selectedFilter: MaintenanceFilter = .all
    @State private var showAddMaintenance = false
    @State private var selectedLog: MaintenanceLog?
    @State private var showDetail = false
    
    enum MaintenanceFilter: String, CaseIterable, Identifiable {
        case all = "All"
        case upcoming = "Upcoming"
        case overdue = "Overdue"
        case completed = "Completed"
        case scheduled = "Scheduled"
        
        var id: String { rawValue }
    }
    
    @State private var filteredLogs: [MaintenanceLog] = []
    @State private var filterTask: Task<Void, Never>?
    
    private func updateFilteredLogs() {
        // Cancel any pending filter task
        filterTask?.cancel()
        
        // Debounce the filtering to prevent excessive updates
        filterTask = Task {
            try? await Task.sleep(nanoseconds: 200_000_000) // 200ms delay
            if !Task.isCancelled {
                await MainActor.run {
                    performFiltering()
                }
            }
        }
    }
    
    private func performFiltering() {
        var logs: [MaintenanceLog]
        
        switch selectedFilter {
        case .all:
            logs = maintenanceLog.maintenanceLogs
        case .upcoming:
            logs = maintenanceLog.upcomingMaintenance()
        case .overdue:
            logs = maintenanceLog.overdueMaintenance()
        case .completed:
            logs = maintenanceLog.logsByStatus(.completed)
        case .scheduled:
            logs = maintenanceLog.logsByStatus(.scheduled)
        }
        
        if !searchQuery.isEmpty {
            logs = logs.filter { log in
                log.ticketNumber.localizedCaseInsensitiveContains(searchQuery) ||
                log.wsmAssetID.localizedCaseInsensitiveContains(searchQuery) ||
                log.serviceTag.localizedCaseInsensitiveContains(searchQuery) ||
                log.description.localizedCaseInsensitiveContains(searchQuery) ||
                log.performedBy.localizedCaseInsensitiveContains(searchQuery)
            }
        }
        
        filteredLogs = logs.sorted { $0.performedDate > $1.performedDate }
    }
    
    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Filter and Search Bar
                VStack(spacing: 12) {
                    Picker("Filter", selection: $selectedFilter) {
                        ForEach(MaintenanceFilter.allCases) { filter in
                            Text(filter.rawValue).tag(filter)
                        }
                    }
                    .pickerStyle(.segmented)
                    
                    HStack {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(.secondary)
                        TextField("Search Ticket #, WSM ID, Service Tag, Description...", text: $searchQuery)
                            .textFieldStyle(.roundedBorder)
                    }
                }
                .padding()
                .background(Color(.secondarySystemBackground))
                
                // Statistics Cards
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 16) {
                        StatCard(title: "Total Logs", value: "\(maintenanceLog.maintenanceLogs.count)", icon: "list.bullet", color: .blue, subtitle: "Maintenance Records")
                        StatCard(title: "Upcoming", value: "\(maintenanceLog.upcomingMaintenanceCount)", icon: "clock", color: .orange, subtitle: "Scheduled")
                        StatCard(title: "Overdue", value: "\(maintenanceLog.overdueMaintenanceCount)", icon: "exclamationmark.triangle", color: .red, subtitle: "Past Due")
                        StatCard(title: "Total Cost", value: "$\(String(format: "%.2f", maintenanceLog.totalMaintenanceCost()))", icon: "dollarsign.circle", color: .green, subtitle: "All Time")
                    }
                    .padding(.horizontal)
                }
                .task {
                    // Pre-calculate statistics to improve performance
                    _ = maintenanceLog.upcomingMaintenanceCount
                    _ = maintenanceLog.overdueMaintenanceCount
                    _ = maintenanceLog.totalMaintenanceCost()
                }
                .padding(.vertical, 8)
                
                // Maintenance Logs List
                if maintenanceLog.maintenanceLogs.isEmpty {
                    VStack(spacing: 16) {
                        ProgressView()
                            .scaleEffect(1.2)
                        Text("Loading maintenance logs...")
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.top, 50)
                } else {
                    List {
                        ForEach(filteredLogs) { log in
                            MaintenanceLogRow(log: log) {
                                selectedLog = log
                                showDetail = true
                            }
                        }
                        .onDelete { indexSet in
                            for index in indexSet {
                                let log = filteredLogs[index]
                                maintenanceLog.deleteMaintenanceLog(log)
                            }
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("Maintenance Log")
            .navigationBarTitleDisplayMode(.large)
            .onChange(of: selectedFilter) { _, _ in
                updateFilteredLogs()
            }
            .onChange(of: searchQuery) { _, _ in
                updateFilteredLogs()
            }
            .onAppear {
                updateFilteredLogs()
            }
            .onDisappear {
                filterTask?.cancel()
                filterTask = nil
            }
            .task {
                // Pre-calculate filtered logs to improve performance
                if filteredLogs.isEmpty {
                    updateFilteredLogs()
                }
            }
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        showAddMaintenance = true
                    } label: {
                        Image(systemName: "plus")
                    }
                }
                
                ToolbarItem(placement: .navigationBarLeading) {
                    ShareLink(item: maintenanceLog.exportToCSV(), preview: SharePreview("MaintenanceLog.csv")) {
                        Image(systemName: "square.and.arrow.up")
                    }
                }
            }
            .sheet(isPresented: $showAddMaintenance) {
                AddMaintenanceLogView()
                    .environmentObject(csv)
                    .environmentObject(maintenanceLog)
            }
            .sheet(isPresented: $showDetail) {
                if let log = selectedLog {
                    MaintenanceLogDetailView(log: log) { updatedLog in
                        maintenanceLog.updateMaintenanceLog(updatedLog)
                    }
                    .environmentObject(csv)
                    .environmentObject(maintenanceLog)
                }
            }
        }
    }
}

struct StatCard: View {
    let title: String
    let value: String
    let icon: String
    let color: Color
    let subtitle: String?
    
    init(title: String, value: String, icon: String, color: Color, subtitle: String? = nil) {
        self.title = title
        self.value = value
        self.icon = icon
        self.color = color
        self.subtitle = subtitle
    }
    
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: icon)
                .font(.title)
                .foregroundStyle(color)
            
            Text(value)
                .font(.title2)
                .fontWeight(.bold)
            
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            
            if let subtitle = subtitle {
                Text(subtitle)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: 120, height: 100)
        .background(Color(.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}

struct MaintenanceLogRow: View {
    let log: MaintenanceLog
    let onTap: () -> Void
    
    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Image(systemName: log.maintenanceType.icon)
                                .font(.title3)
                                .foregroundStyle(.blue)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(log.ticketNumber)
                                    .font(.caption)
                                    .fontWeight(.bold)
                                    .foregroundStyle(.blue)
                                Text(log.wsmAssetID)
                                    .font(.headline)
                                    .lineLimit(1)
                            }
                            Spacer()
                            StatusBadge(status: log.status)
                        }
                        
                        VStack(alignment: .leading, spacing: 2) {
                            Text(log.serviceTag)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                            
                            // Show asset description if available (this would need to be passed in or fetched)
                            if log.serviceTag.isEmpty {
                                Text("No Service Tag")
                                    .font(.caption2)
                                    .foregroundStyle(.red)
                            }
                        }
                    }
                    
                    Spacer()
                    
                    VStack(alignment: .trailing, spacing: 4) {
                        Text(log.performedDate, style: .date)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        
                        if let cost = log.cost {
                            Text("$\(String(format: "%.2f", cost))")
                                .font(.caption)
                                .fontWeight(.medium)
                                .foregroundStyle(.green)
                        }
                    }
                }
                
                Text(log.description)
                    .font(.subheadline)
                    .lineLimit(2)
                    .foregroundStyle(.primary)
                
                HStack {
                    Text("By: \(log.performedBy)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    
                    Spacer()
                    
                    if let nextDate = log.nextMaintenanceDate {
                        Text("Next: \(nextDate, style: .date)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(.vertical, 4)
        }
        .buttonStyle(.plain)
    }
}

struct StatusBadge: View {
    let status: MaintenanceStatus
    
    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(Color(status.color))
                .frame(width: 8, height: 8)
            
            Text(status.rawValue)
                .font(.caption)
                .fontWeight(.medium)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color(status.color).opacity(0.2))
        .foregroundStyle(Color(status.color))
        .clipShape(Capsule())
    }
}

// MARK: - Add Maintenance Log View

struct AddMaintenanceLogView: View {
    @EnvironmentObject var csv: CSVManager
    @EnvironmentObject var maintenanceLog: MaintenanceLogManager
    @Environment(\.dismiss) private var dismiss
    
    @State private var wsmAssetID = ""
    @State private var serviceTag = ""
    @State private var maintenanceType: MaintenanceType = .preventive
    @State private var description = ""
    @State private var performedBy = ""
    @State private var performedDate = Date()
    @State private var nextMaintenanceDate: Date?
    @State private var cost: String = ""
    @State private var notes = ""
    @State private var status: MaintenanceStatus = .completed
    @State private var showAssetPicker = false
    @State private var selectedAsset: AssetRecord?
    
    var body: some View {
        NavigationStack {
            Form {
                Section("Asset Information") {
                    HStack {
                        TextField("WSM Asset ID", text: $wsmAssetID)
                            .textInputAutocapitalization(.none)
                            .autocorrectionDisabled(true)
                        
                        Button("Find Asset") {
                            showAssetPicker = true
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                    }
                    
                    // Preview ticket number
                    if !wsmAssetID.isEmpty && !maintenanceType.rawValue.isEmpty {
                        HStack {
                            Text("Ticket Number:")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(generatePreviewTicketNumber())
                                .font(.caption)
                                .fontWeight(.medium)
                                .foregroundStyle(.blue)
                            Spacer()
                        }
                        .padding(.vertical, 4)
                        .padding(.horizontal, 8)
                        .background(Color.blue.opacity(0.1))
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                    }
                    
                    if !wsmAssetID.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Service Tag: \(serviceTag.isEmpty ? "—" : serviceTag)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            
                            // Show asset details if available
                            if let asset = selectedAsset {
                                Text("Description: \(asset.fields["Asset Description"] ?? "—")")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                                
                                if let itemType = asset.fields["Item Type"], !itemType.isEmpty {
                                    Text("Type: \(itemType)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
                
                Section("Maintenance Details") {
                    Picker("Type", selection: $maintenanceType) {
                        ForEach(MaintenanceType.allCases) { type in
                            Label(type.rawValue, systemImage: type.icon).tag(type)
                        }
                    }
                    .pickerStyle(.menu)
                    
                    TextField("Description", text: $description, axis: .vertical)
                        .lineLimit(3...6)
                    
                    TextField("Performed By", text: $performedBy)
                        .textInputAutocapitalization(.words)
                    
                    DatePicker("Performed Date", selection: $performedDate, displayedComponents: .date)
                    
                    Picker("Status", selection: $status) {
                        ForEach(MaintenanceStatus.allCases) { status in
                            Text(status.rawValue).tag(status)
                        }
                    }
                    .pickerStyle(.menu)
                }
                
                Section("Additional Information") {
                    DatePicker("Next Maintenance Date", selection: Binding<Date>(
                        get: { nextMaintenanceDate ?? Date() },
                        set: { nextMaintenanceDate = $0 }
                    ), displayedComponents: .date)
                    .onChange(of: nextMaintenanceDate) { oldValue, newValue in
                        if newValue != nil {
                            nextMaintenanceDate = newValue
                        }
                    }
                    
                    TextField("Cost", text: $cost)
                        .keyboardType(.decimalPad)
                    
                    TextField("Notes", text: $notes, axis: .vertical)
                        .lineLimit(2...4)
                }
            }
            .navigationTitle("Add Maintenance Log")
            .navigationBarTitleDisplayMode(.inline)
            .navigationBarBackButtonHidden(false)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                    .controlSize(.large)
                }
                
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        saveMaintenanceLog()
                    }
                    .controlSize(.large)
                    .disabled(wsmAssetID.isEmpty || description.isEmpty || performedBy.isEmpty)
                }
            }
            .sheet(isPresented: $showAssetPicker) {
                AssetPickerView { asset in
                    wsmAssetID = asset.fields["WSM Asset ID"] ?? ""
                    serviceTag = asset.serviceTag
                    selectedAsset = asset
                }
                .environmentObject(csv)
                .environmentObject(maintenanceLog)
            }
        }
    }
    
    private func generatePreviewTicketNumber() -> String {
        let calendar = Calendar.current
        let currentYear = calendar.component(.year, from: Date())
        
        // Count existing logs for this type in current year
        let yearLogs = maintenanceLog.maintenanceLogs.filter { log in
            calendar.component(.year, from: log.createdAt) == currentYear &&
            log.maintenanceType == maintenanceType
        }
        
        let sequenceNumber = yearLogs.count + 1
        let typePrefix = maintenanceType.shortPrefix
        return String(format: "MT-%04d-%@-%03d", currentYear, typePrefix, sequenceNumber)
    }
    
    private func saveMaintenanceLog() {
        maintenanceLog.addMaintenanceLog(
            wsmAssetID: wsmAssetID.trimmingCharacters(in: .whitespacesAndNewlines),
            serviceTag: serviceTag.trimmingCharacters(in: .whitespacesAndNewlines),
            maintenanceType: maintenanceType,
            description: description.trimmingCharacters(in: .whitespacesAndNewlines),
            performedBy: performedBy.trimmingCharacters(in: .whitespacesAndNewlines),
            performedDate: performedDate,
            nextMaintenanceDate: nextMaintenanceDate,
            cost: Double(cost.trimmingCharacters(in: .whitespacesAndNewlines)),
            notes: notes.trimmingCharacters(in: .whitespacesAndNewlines),
            status: status
        )
        dismiss()
    }
}

// MARK: - Asset Picker View

struct AssetPickerView: View {
    @EnvironmentObject var csv: CSVManager
    @EnvironmentObject var maintenanceLog: MaintenanceLogManager
    @Environment(\.dismiss) private var dismiss
    @State private var searchQuery = ""
    let onSelect: (AssetRecord) -> Void
    
    @State private var filteredAssets: [AssetRecord] = []
    @State private var searchTask: Task<Void, Never>?
    
    private func updateFilteredAssets() {
        // Cancel any pending search task
        searchTask?.cancel()
        
        // Debounce the search to prevent excessive filtering
        searchTask = Task {
            try? await Task.sleep(nanoseconds: 300_000_000) // 300ms delay
            if !Task.isCancelled {
                await MainActor.run {
                    performAssetFiltering()
                }
            }
        }
    }
    
    private func performAssetFiltering() {
        guard !searchQuery.isEmpty else { 
            filteredAssets = []
            return 
        }
        let query = searchQuery.lowercased()
        filteredAssets = csv.rows.compactMap { row in
            let hit = row.contains { key, val in
                key.lowercased().contains(query) || val.lowercased().contains(query)
            }
            return hit ? AssetRecord(fields: row) : nil
        }
    }
    
    var body: some View {
        NavigationStack {
            VStack {
                TextField("Search by WSM ID, Service Tag, or Description...", text: $searchQuery)
                    .textFieldStyle(.roundedBorder)
                    .padding()
                    .onChange(of: searchQuery) { _, _ in
                        updateFilteredAssets()
                    }
                
                List(filteredAssets) { asset in
                    Button {
                        onSelect(asset)
                        dismiss()
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(asset.fields["WSM Asset ID"] ?? "—")
                                    .font(.headline)
                                Spacer()
                                Text(asset.serviceTag)
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                            
                            Text(asset.fields["Asset Description"] ?? "")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                            
                            // Show maintenance count if available
                            let wsmAssetID = asset.fields["WSM Asset ID"] ?? ""
                            if !wsmAssetID.isEmpty {
                                let maintenanceCount = maintenanceLog.safeMaintenanceCount(for: wsmAssetID)
                                if maintenanceCount > 0 {
                                    HStack {
                                        Label("\(maintenanceCount) maintenance record(s)", systemImage: "wrench.and.screwdriver")
                                            .font(.caption2)
                                            .foregroundStyle(.blue)
                                        Spacer()
                                    }
                                }
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .navigationTitle("Select Asset")
            .navigationBarTitleDisplayMode(.inline)
            .navigationBarBackButtonHidden(false)
            .onAppear {
                updateFilteredAssets()
            }
            .onDisappear {
                searchTask?.cancel()
                searchTask = nil
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                    .controlSize(.large)
                }
            }
        }
    }
}

// MARK: - Maintenance Log Detail View

struct MaintenanceLogDetailView: View {
    @EnvironmentObject var csv: CSVManager
    let log: MaintenanceLog
    let onUpdate: (MaintenanceLog) -> Void
    @Environment(\.dismiss) private var dismiss
    
    @State private var isEditing = false
    @State private var editedLog: MaintenanceLog
    
    init(log: MaintenanceLog, onUpdate: @escaping (MaintenanceLog) -> Void) {
        self.log = log
        self.onUpdate = onUpdate
        self._editedLog = State(initialValue: log)
    }
    
    var body: some View {
        NavigationStack {
            Form {
                Section("Ticket Information") {
                    LabeledContent("Ticket Number", value: log.ticketNumber)
                        .font(.headline)
                        .foregroundStyle(.blue)
                }
                
                Section("Asset Information") {
                    LabeledContent("WSM Asset ID", value: log.wsmAssetID)
                    LabeledContent("Service Tag", value: log.serviceTag)
                    
                    if let asset = csv.record(forScanned: log.serviceTag) {
                        LabeledContent("Asset Description", value: asset.fields["Asset Description"] ?? "—")
                        
                        // Show additional asset details
                        if let itemType = asset.fields["Item Type"], !itemType.isEmpty {
                            LabeledContent("Item Type", value: itemType)
                        }
                        if !asset.serialNumber.isEmpty {
                            LabeledContent("Serial Number", value: asset.serialNumber)
                        }
                        if !asset.startDateString.isEmpty {
                            LabeledContent("Start Date", value: asset.startDateString)
                        }
                    }
                }
                
                Section("Maintenance Details") {
                    if isEditing {
                        Picker("Type", selection: $editedLog.maintenanceType) {
                            ForEach(MaintenanceType.allCases) { type in
                                Label(type.rawValue, systemImage: type.icon).tag(type)
                            }
                        }
                        .pickerStyle(.menu)
                        
                        TextField("Description", text: $editedLog.description, axis: .vertical)
                            .lineLimit(3...6)
                        
                        TextField("Performed By", text: $editedLog.performedBy)
                        
                        DatePicker("Performed Date", selection: $editedLog.performedDate, displayedComponents: .date)
                        
                        Picker("Status", selection: $editedLog.status) {
                            ForEach(MaintenanceStatus.allCases) { status in
                                Text(status.rawValue).tag(status)
                            }
                        }
                        .pickerStyle(.menu)
                    } else {
                        LabeledContent("Type", value: log.maintenanceType.rawValue)
                        LabeledContent("Description", value: log.description)
                        LabeledContent("Performed By", value: log.performedBy)
                        LabeledContent("Performed Date", value: log.performedDate, format: .dateTime)
                        LabeledContent("Status", value: log.status.rawValue)
                    }
                }
                
                Section("Additional Information") {
                    if isEditing {
                        DatePicker("Next Maintenance Date", selection: Binding<Date>(
                            get: { editedLog.nextMaintenanceDate ?? Date() },
                            set: { editedLog.nextMaintenanceDate = $0 }
                        ), displayedComponents: .date)
                        .onChange(of: editedLog.nextMaintenanceDate) { oldValue, newValue in
                            if newValue != nil {
                                editedLog.nextMaintenanceDate = newValue
                            }
                        }
                        
                        TextField("Cost", value: $editedLog.cost, format: .currency(code: "USD"))
                            .keyboardType(.decimalPad)
                        
                        TextField("Notes", text: $editedLog.notes, axis: .vertical)
                            .lineLimit(2...4)
                    } else {
                        if let nextDate = log.nextMaintenanceDate {
                            LabeledContent("Next Maintenance", value: nextDate, format: .dateTime)
                        }
                        
                        if let cost = log.cost {
                            LabeledContent("Cost", value: cost, format: .currency(code: "USD"))
                        }
                        
                        if !log.notes.isEmpty {
                            LabeledContent("Notes", value: log.notes)
                        }
                    }
                }
                
                Section("System Information") {
                    LabeledContent("Created", value: log.createdAt, format: .dateTime)
                    LabeledContent("Last Updated", value: log.updatedAt, format: .dateTime)
                }
            }
            .navigationTitle("Maintenance Details")
            .navigationBarTitleDisplayMode(.inline)
            .navigationBarBackButtonHidden(false)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Done") {
                        dismiss()
                    }
                    .controlSize(.large)
                }
                
                ToolbarItem(placement: .navigationBarTrailing) {
                    if isEditing {
                        Button("Save") {
                            onUpdate(editedLog)
                            dismiss()
                        }
                        .controlSize(.large)
                    } else {
                        Button("Edit") {
                            isEditing = true
                        }
                        .controlSize(.large)
                    }
                }
            }
        }
    }
}

// MARK: - Import/Export Tab

struct ImportExportTab: View {
    @EnvironmentObject var csv: CSVManager
    @EnvironmentObject var maintenanceLog: MaintenanceLogManager
    @State private var showImportPicker = false
    @State private var lastImportSummary: String?
    @State private var allowAddTag = true
    @State private var fallbackTagColumn = "Asset ID"

    var body: some View {
        NavigationStack {
            Form {
                Section("Import (Merge Only Empty Fields)") {
                    Toggle("Add Service Tag if missing (from fallback column)", isOn: $allowAddTag)
                    TextField("Fallback column for missing Service Tag", text: $fallbackTagColumn)
                        .textInputAutocapitalization(.words)
                    Button { showImportPicker = true } label: {
                        Label("Import & Merge CSV", systemImage: "square.and.arrow.down")
                    }
                    .buttonStyle(.borderedProminent)
                    if let s = lastImportSummary {
                        Text(s).font(.footnote).foregroundStyle(.secondary)
                    }
                }
                Section("Export") {
                    ShareLink(item: csv.csvURL, preview: SharePreview("Asset Report.csv")) {
                        Label("Share Current CSV", systemImage: "square.and.arrow.up")
                    }
                    
                    ShareLink(item: maintenanceLog.exportToCSV(), preview: SharePreview("MaintenanceLog.csv")) {
                        Label("Share Maintenance Log", systemImage: "wrench.and.screwdriver")
                    }
                }
                Section("Storage") {
                    LabeledContent("CSV Path", value: csv.csvURL.lastPathComponent)
                    LabeledContent("JSON Cache", value: csv.jsonURL.lastPathComponent)
                    Button {
                        try? csv.save()
                        AudioServicesPlaySystemSound(1113)
                    } label: { Label("Write CSV & Cache Now", systemImage: "tray.and.arrow.down") }
                }
                
                Section("Maintenance Log") {
                    LabeledContent("Total Logs", value: "\(maintenanceLog.maintenanceCount())")
                    LabeledContent("Total Cost", value: "$\(String(format: "%.2f", maintenanceLog.totalMaintenanceCost()))")
                    LabeledContent("Upcoming", value: "\(maintenanceLog.upcomingMaintenance().count)")
                    LabeledContent("Overdue", value: "\(maintenanceLog.overdueMaintenance().count)")
                    
                    // Show next ticket number
                    let nextTicketNumber = generateNextTicketNumber()
                    LabeledContent("Next Ticket", value: nextTicketNumber)
                        .foregroundStyle(.blue)
                    
                    LabeledContent("JSON Path", value: maintenanceLog.jsonURL.lastPathComponent)
                }
            }
            .navigationTitle("Import / Export")
            .sheet(isPresented: $showImportPicker) {
                ImportMergeSheet(allowAddTag: allowAddTag, fallbackTagColumn: fallbackTagColumn) { summary in
                    lastImportSummary = summary
                }
                .environmentObject(csv)
                .environmentObject(maintenanceLog)
            }
        }
    }
    
    private func generateNextTicketNumber() -> String {
        let calendar = Calendar.current
        let currentYear = calendar.component(.year, from: Date())
        
        // Count existing logs for current year
        let yearLogs = maintenanceLog.maintenanceLogs.filter { log in
            calendar.component(.year, from: log.createdAt) == currentYear
        }
        
        let sequenceNumber = yearLogs.count + 1
        return String(format: "MT-%04d-PRE-%03d", currentYear, sequenceNumber)
    }
}

struct ImportMergeSheet: UIViewControllerRepresentable {
    @EnvironmentObject var csv: CSVManager
    @EnvironmentObject var maintenanceLog: MaintenanceLogManager
    let allowAddTag: Bool
    let fallbackTagColumn: String
    var onDone: (String) -> Void

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [
            UTType.commaSeparatedText, UTType.plainText, UTType.data
        ])
        picker.allowsMultipleSelection = false
        picker.delegate = context.coordinator
        return picker
    }
    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}
    func makeCoordinator() -> Coord { Coord(self) }

    final class Coord: NSObject, UIDocumentPickerDelegate {
        let parent: ImportMergeSheet
        init(_ parent: ImportMergeSheet) { self.parent = parent }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            guard let url = urls.first else { return }
            let needStop = url.startAccessingSecurityScopedResource()
            defer { if needStop { url.stopAccessingSecurityScopedResource() } }
            do {
                let result = try parent.csv.mergeFromCSV(at: url,
                                                         fallbackTagColumn: parent.fallbackTagColumn,
                                                         allowAddTag: parent.allowAddTag)
                let msg = "Imported: \(result.added) added, \(result.updated) updated, \(result.skippedNoKey) skipped."
                AudioServicesPlaySystemSound(1113)
                parent.onDone(msg)
            } catch {
                AudioServicesPlaySystemSound(1057)
                parent.onDone("Import failed: \(error.localizedDescription)")
            }
        }
        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            parent.onDone("Import canceled.")
        }
    }
}

// MARK: - Detail Screen (3-pane swipe: Info • Locations • Fields)

enum ItemType: String, CaseIterable, Identifiable { case box = "Box", monitor = "Monitor"; var id: String { rawValue } }
private enum AssetPane: Hashable { case info, locations, fields, duplicates, maintenance }

struct DetailView: View {
    @EnvironmentObject var csv: CSVManager
    @EnvironmentObject var maintenanceLog: MaintenanceLogManager
    @State var record: AssetRecord
    var onSave: (AssetRecord) -> Void

    // Editable map of ALL fields
    @State private var allFields: [String: String] = [:]

    // Quick UI state
    @State private var itemType: ItemType = .box
    @State private var packedReady: Bool = false
    @State private var shippingLabelPrepared: Bool = false
    @State private var trackingNumber: String = ""
    @State private var carrierName: String = ""
    @State private var shipDate: Date? = nil
    @State private var shipped: Bool = false
    @State private var shippedAt: String = ""

    // Separate locations
    @State private var boxLocation: String = ""
    @State private var monitorLocation: String = ""
    @State private var standBaseID: String = ""
    @State private var standNeckID: String = ""
    
    // WSM Asset ID
    @State private var wsmAssetID: String = ""
    @State private var wsmAssetIDLocked: Bool = false
    @State private var wsmAssetIDTimer: Timer?
    @State private var wsmAssetIDLastInput: Date = Date()

    // Box Tag validation state
    enum BoxTagStatus { case unknown, matched, notFound }
    @State private var boxTagInput: String = ""
    @State private var boxTagLocked: Bool = false
    @State private var boxTagStatus: BoxTagStatus = .unknown

    // Current page (for swipe pager)
    @State private var currentPane: AssetPane = .info
    
    // Service Tag editing + duplicates
    @State private var allowEditServiceTag: Bool = false
    @State private var originalServiceTag: String = ""
    @State private var showTagConflictAlert: Bool = false
    @State private var assetIDDuplicates: [AssetRecord] = []
    @State private var showDuplicateManagementAlert: Bool = false
    @State private var pendingSaveRecord: AssetRecord?
    @State private var selectedDuplicates: Set<String> = []
    @State private var showDeleteConfirmation: Bool = false

    var body: some View {
        NavigationStack {
            TabView(selection: $currentPane) {
                infoPane
                    .tag(AssetPane.info)
                    .padding(.horizontal)
                    .padding(.top, 8)

                locationsPane
                    .tag(AssetPane.locations)
                    .padding(.horizontal)
                    .padding(.top, 8)

                fieldsPane
                    .tag(AssetPane.fields)
                    .padding(.horizontal)
                    .padding(.top, 8)
                
                duplicatesPane
                    .tag(AssetPane.duplicates)
                    .padding(.horizontal)
                    .padding(.top, 8)
                
                maintenancePane
                    .tag(AssetPane.maintenance)
                    .padding(.horizontal)
                    .padding(.top, 8)
            }
            .tabViewStyle(.page(indexDisplayMode: .automatic)) // swipe left/right
            .navigationTitle("Asset Details")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        var updated = record
                        var map = allFields
                        map["Item Type"] = itemType.rawValue
                        map["Packed and Ready"] = packedReady ? "Yes" : "No"
                        map["Shipping Label Prepared"] = shippingLabelPrepared ? "Yes" : "No"
                        map["Tracking Number"] = trackingNumber
                        map["Carrier Name"] = carrierName
                        map["Ship Date"] = shipDate.map { dateOnly($0) } ?? ""
                        map["Shipped"] = shipped ? "Yes" : "No"
                        if shipped {
                            if shippedAt.isEmpty { shippedAt = timestampNow() }
                            map["Shipped At"] = shippedAt
                        } else {
                            map["Shipped At"] = ""
                        }
                        map["Box Location"] = boxLocation
                        map["Monitor Location"] = monitorLocation
                        map["Stand Base ID"] = standBaseID
                        map["Stand Neck ID"] = standNeckID
                        map["Box Tag"] = boxTagLocked ? boxTagInput : "" // only persist on match/lock
                        map["WSM Asset ID"] = wsmAssetID
                        
                        // Check if Service Tag changed
                        let newServiceTag = map["Service Tag"] ?? ""
                        if newServiceTag != originalServiceTag && !newServiceTag.isEmpty {
                            // Check for duplicates
                            if csv.hasServiceTag(newServiceTag, excluding: originalServiceTag) {
                                showTagConflictAlert = true
                                return
                            }
                            
                            // Update Asset ID duplicates list
                            let currentAssetID = (map["Asset ID"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                            assetIDDuplicates = csv.records(withAssetID: currentAssetID, excludingServiceTag: newServiceTag)
                        }
                        
                        updated.fields = map
                        
                        // Check if there are duplicates to manage
                        let currentAssetID = (map["Asset ID"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                        if !currentAssetID.isEmpty && !assetIDDuplicates.isEmpty {
                            pendingSaveRecord = updated
                            showDuplicateManagementAlert = true
                            return
                        }
                        
                        // No duplicates, save normally
                        saveRecord(updated)
                    }
                    .controlSize(.large)
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { onSave(record) }
                    .controlSize(.large)
                }
            }
            .onAppear {
                // Seed editable map with all headers
                var map = record.fields
                for h in csv.headers where map[h] == nil { map[h] = "" }

                // Pull UI state
                itemType = ItemType(rawValue: map["Item Type"] ?? "") ?? .box
                packedReady = (map["Packed and Ready"] ?? "").lowercased().trimmingCharacters(in: .whitespaces) == "yes"
                shippingLabelPrepared = (map["Shipping Label Prepared"] ?? "").lowercased().trimmingCharacters(in: .whitespaces) == "yes"
                trackingNumber = map["Tracking Number"] ?? ""
                carrierName = map["Carrier Name"] ?? ""
                shipDate = parseDateOnly(map["Ship Date"] ?? "")
                shipped = (map["Shipped"] ?? "").lowercased().trimmingCharacters(in: .whitespaces) == "yes"
                shippedAt = map["Shipped At"] ?? ""

                boxLocation = map["Box Location"] ?? ""
                monitorLocation = map["Monitor Location"] ?? ""
                standBaseID = map["Stand Base ID"] ?? ""
                standNeckID = map["Stand Neck ID"] ?? ""
                
                wsmAssetID = map["WSM Asset ID"] ?? ""
                // Start unlocked if empty, locked if has data (but user can override)
                wsmAssetIDLocked = !wsmAssetID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

                boxTagInput = map["Box Tag"] ?? ""
                if !boxTagInput.isEmpty,
                   let found = csv.record(forScanned: boxTagInput),
                   (found.fields["Item Type"] ?? "").lowercased().trimmingCharacters(in: .whitespaces) == "box" {
                    boxTagStatus = .matched
                    boxTagLocked = true
                } else if !boxTagInput.isEmpty {
                    boxTagStatus = .notFound
                    boxTagLocked = false
                }

                // Store original Service Tag for duplicate checks
                originalServiceTag = record.serviceTag
                
                // Pre-load duplicates for current Asset ID
                let currentAssetID = (map["Asset ID"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                assetIDDuplicates = csv.records(withAssetID: currentAssetID, excludingServiceTag: originalServiceTag)
                
                allFields = map
            }
            .onDisappear {
                // Clean up timer to prevent memory leaks
                wsmAssetIDTimer?.invalidate()
                wsmAssetIDTimer = nil
            }
            .alert("Manage Duplicates", isPresented: $showDuplicateManagementAlert) {
                Button("Save Without Deleting") {
                    if let record = pendingSaveRecord {
                        saveRecord(record)
                    }
                }
                Button("Save & Delete Duplicates", role: .destructive) {
                    if let record = pendingSaveRecord {
                        let result = csv.replaceRecord(record, deleteDuplicates: true)
                        try? csv.save()
                        onSave(record)
                        AudioServicesPlaySystemSound(1113)
                        if result.duplicatesDeleted > 0 {
                            // Update the duplicates list
                            let currentAssetID = (record.fields["Asset ID"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                            assetIDDuplicates = csv.records(withAssetID: currentAssetID, excludingServiceTag: record.serviceTag)
                        }
                    }
                }
                Button("Cancel", role: .cancel) { }
            } message: {
                Text("This Asset ID has \(assetIDDuplicates.count) duplicate record(s). Would you like to delete them when saving this record?")
            }
            .alert("Service Tag Conflict", isPresented: $showTagConflictAlert) {
                Button("OK") { }
            } message: {
                Text("A record with this Service Tag already exists. Please use a different Service Tag or edit the existing record.")
            }
            .alert("Confirm Deletion", isPresented: $showDeleteConfirmation) {
                Button("Cancel", role: .cancel) { }
                Button("Delete Selected", role: .destructive) {
                    deleteSelectedDuplicates()
                }
            } message: {
                Text("Are you sure you want to delete \(selectedDuplicates.count) selected duplicate record(s)? This action cannot be undone.")
            }
        }
    }
    
    // MARK: - Helper Methods
    
    private func saveRecord(_ record: AssetRecord) {
        let _ = csv.replaceRecord(record)
        try? csv.save()
        onSave(record)
        AudioServicesPlaySystemSound(1113)
    }
    
    private func deleteSelectedDuplicates() {
        let currentAssetID = (allFields["Asset ID"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        
        // Delete selected duplicates from CSV
        for serviceTag in selectedDuplicates {
            if let index = csv.rows.firstIndex(where: { ($0["Service Tag"] ?? "") == serviceTag }) {
                csv.rows.remove(at: index)
            }
        }
        
        // Save changes
        try? csv.save()
        
        // Update local duplicates list
        assetIDDuplicates = csv.records(withAssetID: currentAssetID, excludingServiceTag: record.serviceTag)
        
        // Clear selection
        selectedDuplicates.removeAll()
        
        // Play success sound
        AudioServicesPlaySystemSound(1113)
    }
    
    private func handleWSMAssetIDChange(_ newValue: String) {
        let trimmedValue = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
        
        // Cancel any existing timer
        wsmAssetIDTimer?.invalidate()
        
        if !trimmedValue.isEmpty {
            // Update last input time
            wsmAssetIDLastInput = Date()
            
            // Start a timer to wait for scanner completion
            // Most barcode scanners send data quickly, so we use a short delay
            wsmAssetIDTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: false) { _ in
                DispatchQueue.main.async {
                    // Check if the value hasn't changed in the last 0.5 seconds
                    let timeSinceLastInput = Date().timeIntervalSince(wsmAssetIDLastInput)
                    if timeSinceLastInput >= 0.5 {
                        // Scanner has finished sending data, provide feedback but don't auto-lock
                        AudioServicesPlaySystemSound(1113) // Success sound
                    }
                }
            }
        }
    }

    // MARK: - Pane 1: Info (IDs, dates, Box Tag validation, shipping flow)

    private var infoPane: some View {
        let green = Color(red: 34/255, green: 139/255, blue: 34/255) // #228B22

        return ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                // Service Tag (editable with toggle)
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Service Tag").font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Button(allowEditServiceTag ? "Lock" : "Edit") {
                            allowEditServiceTag.toggle()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                    }
                    
                    if allowEditServiceTag {
                        TextField("Service Tag", text: binding(for: "Service Tag"))
                            .textInputAutocapitalization(.none)
                            .autocorrectionDisabled(true)
                            .textFieldStyle(.roundedBorder)
                    } else {
                        Text(record.serviceTag.isEmpty ? "—" : record.serviceTag)
                            .font(.headline)
                            .textSelection(.enabled)
                    }
                }
                
                // WSM Asset ID (editable with toggle)
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("WSM Asset ID").font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Button(wsmAssetIDLocked ? "Unlock" : "Lock") {
                            wsmAssetIDLocked.toggle()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                    }
                    
                    if wsmAssetIDLocked {
                        Text(wsmAssetID.isEmpty ? "—" : wsmAssetID)
                            .font(.headline)
                            .textSelection(.enabled)
                    } else {
                        TextField("Enter WSM Asset ID", text: $wsmAssetID)
                            .textInputAutocapitalization(.none)
                            .autocorrectionDisabled(true)
                            .textFieldStyle(.roundedBorder)
                            .onChange(of: wsmAssetID) { oldValue, newValue in
                                handleWSMAssetIDChange(newValue)
                            }
                    }
                }
                
                // Asset ID duplicates info
                let currentAssetID = (allFields["Asset ID"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let duplicates = csv.records(withAssetID: currentAssetID, excludingServiceTag: originalServiceTag)
                if !currentAssetID.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Asset ID: \(currentAssetID)").bold()
                            Spacer()
                            if duplicates.isEmpty {
                                Label("No duplicates", systemImage: "checkmark.seal").foregroundStyle(.green)
                            } else {
                                Label("\(duplicates.count) duplicate\(duplicates.count == 1 ? "" : "s")",
                                      systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                            }
                        }
                        if !duplicates.isEmpty {
                            ForEach(duplicates) { rec in
                                Text("• \(rec.serviceTag) — \(rec.fields["Asset Description"] ?? "")")
                                    .font(.caption)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }

                // Serial + Item Type
                HStack(spacing: 12) {
                    VStack(alignment: .leading) {
                        Text("Serial Number").font(.caption).foregroundStyle(.secondary)
                        TextField("Serial Number", text: binding(for: "Serial Number"))
                            .textInputAutocapitalization(.none).autocorrectionDisabled(true)
                    }
                    VStack(alignment: .leading) {
                        Text("Item Type").font(.caption).foregroundStyle(.secondary)
                        Picker("", selection: $itemType) {
                            ForEach(ItemType.allCases) { t in Text(t.rawValue).tag(t) }
                        }
                        .pickerStyle(.segmented)
                    }
                }

                // Box Tag scan/validate
                Group {
                    Text("Box Tag (scan to validate)").font(.caption).foregroundStyle(.secondary)
                    TextField("Scan Box Tag here", text: $boxTagInput)
                        .disabled(boxTagLocked)
                        .textInputAutocapitalization(.none)
                        .autocorrectionDisabled(true)
                        .submitLabel(.done)
                        .onSubmit { validateBoxTag() }
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(borderColorForBoxTag(), lineWidth: 1.5)
                        )
                    HStack(spacing: 16) {
                        Button { validateBoxTag() } label: {
                            Label("Validate", systemImage: "checkmark.shield")
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .disabled(boxTagLocked)
                        if boxTagStatus == .notFound {
                            Text("<<Scan Again>>").foregroundStyle(.red).font(.footnote)
                        } else if boxTagStatus == .matched {
                            Text("Matched").foregroundStyle(.green).font(.footnote)
                        }
                        if boxTagLocked {
                            Button {
                                boxTagLocked = false
                                boxTagStatus = .unknown
                            } label: { 
                                Label("Unlock", systemImage: "lock.open")
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.large)
                        }
                    }
                }

                Divider().opacity(0.3)

                // Dates & status
                HStack(spacing: 16) {
                    VStack(alignment: .leading) {
                        Text("Start Date").font(.caption).foregroundStyle(.secondary)
                        TextField("dd-MMM-yyyy", text: binding(for: "Start Date"))
                            .textInputAutocapitalization(.none).autocorrectionDisabled(true)
                    }
                    VStack(alignment: .leading) {
                        Text("36-Mo End").font(.caption).foregroundStyle(.secondary)
                        Text(endDateText())
                    }
                    Spacer()
                    Text(statusText())
                        .font(.subheadline)
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(statusText().contains("Before") ? Color.green.opacity(0.15) : Color.red.opacity(0.15))
                        .clipShape(Capsule())
                }

                Divider().opacity(0.3)

                // Packed → shipping flow
                Group {
                    Toggle("Packed and Ready", isOn: $packedReady)
                    if packedReady {
                        Toggle("Shipping Label Prepared", isOn: $shippingLabelPrepared)
                            .padding(.leading, 8)

                        if shippingLabelPrepared {
                            VStack(alignment: .leading, spacing: 8) {
                                TextField("Tracking Number", text: $trackingNumber)
                                    .textInputAutocapitalization(.none).autocorrectionDisabled(true)
                                TextField("Carrier Name", text: $carrierName)
                                    .textInputAutocapitalization(.words)
                                DatePicker("Ship Date", selection: Binding<Date>(
                                    get: { shipDate ?? Date() },
                                    set: { shipDate = $0 }
                                ), displayedComponents: .date)
                                .environment(\.locale, Locale(identifier: "en_US_POSIX"))

                                if shipDate != nil {
                                    Toggle("Shipped", isOn: $shipped)
                                        .onChange(of: shipped) { oldValue, newValue in
                                            shippedAt = newValue ? timestampNow() : ""
                                        }
                                    if !shippedAt.isEmpty {
                                        Text("Shipped At: \(shippedAt)")
                                            .font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                            }
                            .padding(.leading, 8)
                        }
                    }
                }
            }
            .padding(12)
            .background(packedReady ? green.opacity(0.18) : Color(.secondarySystemBackground))
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .stroke(packedReady ? green : Color.gray.opacity(0.25), lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: 14))
        }
    }

    // MARK: - Pane 2: Locations (separate Box & Monitor)

    private var locationsPane: some View {
        ScrollView {
            GroupBox("Locations") {
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading) {
                        Text("Box Location").font(.caption).foregroundStyle(.secondary)
                        TextField("Enter Box Location", text: $boxLocation)
                            .textInputAutocapitalization(.words)
                    }
                    VStack(alignment: .leading) {
                        Text("Monitor Location").font(.caption).foregroundStyle(.secondary)
                        TextField("Enter Monitor Location", text: $monitorLocation)
                            .textInputAutocapitalization(.words)
                    }
                    
                    Divider().opacity(0.3)
                    
                    VStack(alignment: .leading) {
                        Text("Stand Base ID").font(.caption).foregroundStyle(.secondary)
                        TextField("Scan or enter Stand Base ID", text: $standBaseID)
                            .textInputAutocapitalization(.none)
                            .autocorrectionDisabled(true)
                            .textFieldStyle(.roundedBorder)
                    }
                    VStack(alignment: .leading) {
                        Text("Stand Neck ID").font(.caption).foregroundStyle(.secondary)
                        TextField("Scan or enter Stand Neck ID", text: $standNeckID)
                            .textInputAutocapitalization(.none)
                            .autocorrectionDisabled(true)
                            .textFieldStyle(.roundedBorder)
                    }
                }
                .padding(.top, 4)
            }
        }
    }

    // MARK: - Pane 3: All Fields (edit every column)

    private var fieldsPane: some View {
        ScrollView {
            GroupBox("All Fields (editable)") {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(csv.headers.sorted(), id: \.self) { key in
                        if ["Service Tag","Serial Number","Start Date","Box Location","Monitor Location",
                            "Stand Base ID","Stand Neck ID",
                            "Packed and Ready","Item Type","Shipping Label Prepared","Tracking Number",
                            "Carrier Name","Ship Date","Shipped","Shipped At","Box Tag","WSM Asset ID"].contains(key) {
                            // Already handled in other panes
                            EmptyView()
                        } else {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(key).font(.caption).foregroundStyle(.secondary)
                                TextField(key, text: binding(for: key))
                            }
                        }
                    }
                }
            }
        }
    }
    
    // MARK: - Pane 4: Duplicates Management
    
    private var duplicatesPane: some View {
        ScrollView {
            GroupBox("Asset ID Duplicates Management") {
                VStack(alignment: .leading, spacing: 12) {
                    let currentAssetID = (allFields["Asset ID"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    
                    if currentAssetID.isEmpty {
                        Text("No Asset ID set for this record")
                            .foregroundStyle(.secondary)
                            .italic()
                    } else {
                        Text("Asset ID: \(currentAssetID)")
                            .font(.headline)
                        
                        if assetIDDuplicates.isEmpty {
                            VStack(spacing: 8) {
                                Label("No duplicates found", systemImage: "checkmark.seal")
                                    .foregroundStyle(.green)
                                Text("This Asset ID is unique")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 8)
                        } else {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("Found \(assetIDDuplicates.count) duplicate record(s):")
                                    .font(.subheadline)
                                    .foregroundStyle(.orange)
                                
                                ForEach(assetIDDuplicates) { duplicate in
                                    HStack {
                                        Button(action: {
                                            if selectedDuplicates.contains(duplicate.serviceTag) {
                                                selectedDuplicates.remove(duplicate.serviceTag)
                                            } else {
                                                selectedDuplicates.insert(duplicate.serviceTag)
                                            }
                                        }) {
                                            Image(systemName: selectedDuplicates.contains(duplicate.serviceTag) ? "checkmark.square.fill" : "square")
                                                .foregroundStyle(selectedDuplicates.contains(duplicate.serviceTag) ? .blue : .gray)
                                                .font(.title2)
                                        }
                                        .buttonStyle(.plain)
                                        
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(duplicate.serviceTag)
                                                .font(.headline)
                                            Text(duplicate.fields["Asset Description"] ?? "")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                            if let itemType = duplicate.fields["Item Type"], !itemType.isEmpty {
                                                Text("Type: \(itemType)")
                                                    .font(.caption2)
                                                    .foregroundStyle(.secondary)
                                            }
                                        }
                                        
                                        Spacer()
                                    }
                                    .padding(.vertical, 4)
                                    .padding(.horizontal, 8)
                                    .background(Color(.secondarySystemBackground))
                                    .clipShape(RoundedRectangle(cornerRadius: 8))
                                }
                                
                                if !selectedDuplicates.isEmpty {
                                    VStack(spacing: 16) {
                                        Divider()
                                        
                                                                                HStack(spacing: 16) {
                                            Text("Selected: \(selectedDuplicates.count)")
                                                .font(.subheadline)
                                                .foregroundStyle(.secondary)
                                            Spacer()
                                            Button("Clear Selection") {
                                                selectedDuplicates.removeAll()
                                            }
                                            .buttonStyle(.bordered)
                                            .controlSize(.large)
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 6)
                                        }
                                        
                                        Button("Delete Selected Duplicates") {
                                            showDeleteConfirmation = true
                                        }
                                        .buttonStyle(.borderedProminent)
                                        .controlSize(.large)
                                        .tint(.red)
                                        .padding(.horizontal, 16)
                                        .padding(.vertical, 8)
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(.top, 4)
            }
        }
    }
    
    // MARK: - Pane 5: Maintenance History
    
    private var maintenancePane: some View {
        ScrollView {
            GroupBox("Maintenance History") {
                VStack(alignment: .leading, spacing: 12) {
                    let wsmAssetID = (allFields["WSM Asset ID"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    
                    if wsmAssetID.isEmpty {
                        Text("No WSM Asset ID set for this record")
                            .foregroundStyle(.secondary)
                            .italic()
                    } else {
                        HStack {
                            Text("WSM Asset ID: \(wsmAssetID)")
                                .font(.headline)
                            Spacer()
                            let maintenanceCount = maintenanceLog.safeMaintenanceCount(for: wsmAssetID)
                            Text("\(maintenanceCount) maintenance record(s)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        
                        let logs = maintenanceLog.safeLogsForWSMAssetID(wsmAssetID)
                        if logs.isEmpty {
                            VStack(spacing: 8) {
                                Label("No maintenance records", systemImage: "wrench.and.screwdriver")
                                    .foregroundStyle(.secondary)
                                Text("Use the Maintenance tab to add maintenance records")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .multilineTextAlignment(.center)
                            }
                            .padding(.vertical, 20)
                        } else {
                            VStack(spacing: 8) {
                                ForEach(logs) { log in
                                    VStack(alignment: .leading, spacing: 6) {
                                        HStack {
                                            Image(systemName: log.maintenanceType.icon)
                                                .font(.title3)
                                                .foregroundStyle(.blue)
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(log.ticketNumber)
                                                    .font(.caption)
                                                    .fontWeight(.bold)
                                                    .foregroundStyle(.blue)
                                                Text(log.maintenanceType.rawValue)
                                                    .font(.subheadline)
                                                    .fontWeight(.medium)
                                            }
                                            Spacer()
                                            StatusBadge(status: log.status)
                                        }
                                        
                                        Text(log.description)
                                            .font(.caption)
                                            .lineLimit(2)
                                        
                                        HStack {
                                            Text("By: \(log.performedBy)")
                                                .font(.caption2)
                                                .foregroundStyle(.secondary)
                                            Spacer()
                                            Text(log.performedDate, style: .date)
                                                .font(.caption2)
                                                .foregroundStyle(.secondary)
                                        }
                                        
                                        if let cost = log.cost {
                                            HStack {
                                                Text("Cost: $\(String(format: "%.2f", cost))")
                                                    .font(.caption2)
                                                    .foregroundStyle(.green)
                                                Spacer()
                                            }
                                        }
                                        
                                        if let nextDate = log.nextMaintenanceDate {
                                            HStack {
                                                Text("Next: \(nextDate, style: .date)")
                                                    .font(.caption2)
                                                    .foregroundStyle(.orange)
                                                Spacer()
                                            }
                                        }
                                    }
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .background(Color(.secondarySystemBackground))
                                    .clipShape(RoundedRectangle(cornerRadius: 8))
                                }
                            }
                        }
                    }
                }
                .padding(.top, 4)
            }
        }
    }

    // MARK: - Helpers

    private func binding(for key: String) -> Binding<String> {
        Binding<String>(
            get: { allFields[key] ?? "" },
            set: { allFields[key] = $0 }
        )
    }

    private func borderColorForBoxTag() -> Color {
        switch boxTagStatus {
        case .matched: return .green
        case .notFound: return .red
        case .unknown: return Color.gray.opacity(0.35)
        }
    }

    private func validateBoxTag() {
        let code = boxTagInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !code.isEmpty else {
            boxTagStatus = .unknown
            boxTagLocked = false
            return
        }
        if let found = csv.record(forScanned: code),
           (found.fields["Item Type"] ?? "").lowercased().trimmingCharacters(in: .whitespaces) == "box" {
            boxTagStatus = .matched
            boxTagLocked = true
            AudioServicesPlaySystemSound(1113)
        } else {
            boxTagStatus = .notFound
            boxTagLocked = false
            boxTagInput = ""
            AudioServicesPlaySystemSound(1057)
        }
    }

    private func parseDateOnly(_ s: String) -> Date? {
        let f = DateFormatter()
        f.locale = .init(identifier: "en_US_POSIX")
        f.dateFormat = "dd-MMM-yyyy"
        return f.date(from: s)
    }
    private func dateOnly(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = .init(identifier: "en_US_POSIX")
        f.dateFormat = "dd-MMM-yyyy"
        return f.string(from: d)
    }
    private func endDateText() -> String {
        if let s = allFields["Start Date"], let d = parseDateOnly(s),
           let end = Calendar.current.date(byAdding: .month, value: 36, to: d) { return dateOnly(end) }
        return "Unknown"
    }
    private func statusText() -> String {
        if let s = allFields["Start Date"], let d = parseDateOnly(s),
           let end = Calendar.current.date(byAdding: .month, value: 36, to: d) {
            return Date() < end ? "Before 36 months" : "After 36 months"
        }
        return "Unknown"
    }
    private func timestampNow() -> String {
        let f = DateFormatter()
        f.locale = .init(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f.string(from: Date())
    }
}

// MARK: - HID Text Field (kept focused for keyboard scanners)

struct HIDScanField: UIViewRepresentable {
    static weak var global: UITextField?
    @EnvironmentObject var maintenanceLog: MaintenanceLogManager
    @Binding var text: String
    var onCommit: (String) -> Void

    func makeUIView(context: Context) -> UITextField {
        let tf = UITextField(frame: .zero)
        tf.delegate = context.coordinator
        tf.autocorrectionType = .no
        tf.autocapitalizationType = .none
        tf.spellCheckingType = .no
        tf.returnKeyType = .done
        DispatchQueue.main.async { tf.becomeFirstResponder(); HIDScanField.global = tf }
        return tf
    }
    func updateUIView(_ uiView: UITextField, context: Context) {}
    func makeCoordinator() -> Coord { Coord(this: self) }

    static func becomeGlobalFirstResponder() {
        DispatchQueue.main.async { _ = HIDScanField.global?.becomeFirstResponder() }
    }

    final class Coord: NSObject, UITextFieldDelegate {
        let parent: HIDScanField
        init(this: HIDScanField) { self.parent = this }

        func textField(_ textField: UITextField,
                       shouldChangeCharactersIn range: NSRange,
                       replacementString string: String) -> Bool {
            if string.contains("\n") || string.contains("\r") {
                let current = textField.text ?? ""
                let ns = current as NSString
                let newVal = ns.replacingCharacters(in: range, with: "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                parent.text = newVal
                AudioServicesPlaySystemSound(1104)
                parent.onCommit(newVal)
                textField.text = ""
                return false
            } else {
                let current = textField.text ?? ""
                let ns = current as NSString
                let newVal = ns.replacingCharacters(in: range, with: string)
                parent.text = newVal
                return true
            }
        }

        func textFieldShouldReturn(_ textField: UITextField) -> Bool {
            let val = (textField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            parent.text = val
            parent.onCommit(val)
            textField.text = ""
            return false
        }
    }
}

// MARK: - CSV Import Sheet (initial import to Documents)

struct CSVImportSheet: UIViewControllerRepresentable {
    @EnvironmentObject var csv: CSVManager
    @EnvironmentObject var maintenanceLog: MaintenanceLogManager
    @Binding var isPresented: Bool

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [
            UTType.commaSeparatedText, UTType.plainText, UTType.data
        ])
        picker.allowsMultipleSelection = false
        picker.delegate = context.coordinator
        return picker
    }
    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}
    func makeCoordinator() -> Coord { Coord(self) }

    final class Coord: NSObject, UIDocumentPickerDelegate {
        let parent: CSVImportSheet
        init(_ parent: CSVImportSheet) { self.parent = parent }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            guard let url = urls.first else { return }
            let needStop = url.startAccessingSecurityScopedResource()
            defer { if needStop { url.stopAccessingSecurityScopedResource() } }
            do {
                try parent.csv.importCSV(from: url)
                parent.isPresented = false
            } catch {
                AudioServicesPlaySystemSound(1053)
                print("Import error:", error.localizedDescription)
            }
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            if !parent.csv.ensurePresent() { AudioServicesPlaySystemSound(1053) }
            else { parent.isPresented = false }
        }
    }
}

