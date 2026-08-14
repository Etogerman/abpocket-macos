import Foundation
import SQLite3

enum ClipboardRepositoryError: LocalizedError {
    case cannotOpenDatabase(String)
    case itemNotFound
    case sqlite(message: String)

    var errorDescription: String? {
        switch self {
        case let .cannotOpenDatabase(message): "Не удалось открыть базу данных: \(message)"
        case .itemNotFound: "Элемент истории не найден"
        case let .sqlite(message): "Ошибка SQLite: \(message)"
        }
    }
}

@MainActor
final class ClipboardRepository {
    let databaseURL: URL
    private var database: OpaquePointer?

    init(applicationSupportURL: URL) throws {
        try FileManager.default.createDirectory(at: applicationSupportURL, withIntermediateDirectories: true)
        databaseURL = applicationSupportURL.appending(path: "Clipboard.sqlite3")

        let flags = SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX
        guard sqlite3_open_v2(databaseURL.path, &database, flags, nil) == SQLITE_OK else {
            let message = database.map { String(cString: sqlite3_errmsg($0)) } ?? "Неизвестная ошибка"
            sqlite3_close(database)
            database = nil
            throw ClipboardRepositoryError.cannotOpenDatabase(message)
        }

        try execute("PRAGMA journal_mode = WAL;")
        try execute("PRAGMA synchronous = NORMAL;")
        try execute("PRAGMA foreign_keys = ON;")
        try migrate()
    }

    func upsert(_ proposedItem: ClipboardItem) throws -> ClipboardItem {
        try execute("BEGIN IMMEDIATE TRANSACTION;")
        do {
            let sql = """
                INSERT INTO clipboard_items (
                    id, content_hash, kind, plain_text, rtf_data, html_data, media_path,
                    file_urls, internal_byte_count, created_at, copied_at, source_name,
                    source_bundle_id, is_favorite, favorite_title, edited_text,
                    ocr_text, ocr_status, ocr_updated_at, ocr_error_code
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(content_hash) DO UPDATE SET
                    kind = excluded.kind,
                    plain_text = excluded.plain_text,
                    rtf_data = COALESCE(excluded.rtf_data, clipboard_items.rtf_data),
                    html_data = COALESCE(excluded.html_data, clipboard_items.html_data),
                    media_path = COALESCE(excluded.media_path, clipboard_items.media_path),
                    file_urls = excluded.file_urls,
                    internal_byte_count = excluded.internal_byte_count,
                    copied_at = excluded.copied_at,
                    source_name = excluded.source_name,
                    source_bundle_id = excluded.source_bundle_id;
                """

            let statement = try prepare(sql)
            defer { sqlite3_finalize(statement) }
            bind(proposedItem.id.uuidString, to: 1, in: statement)
            bind(proposedItem.contentHash, to: 2, in: statement)
            bind(proposedItem.kind.rawValue, to: 3, in: statement)
            bind(proposedItem.plainText, to: 4, in: statement)
            bind(proposedItem.rtfData, to: 5, in: statement)
            bind(proposedItem.htmlData, to: 6, in: statement)
            bind(proposedItem.mediaPath, to: 7, in: statement)
            bind(encodeFileURLs(proposedItem.fileURLs), to: 8, in: statement)
            sqlite3_bind_int64(statement, 9, proposedItem.internalByteCount)
            sqlite3_bind_double(statement, 10, proposedItem.createdAt.timeIntervalSince1970)
            sqlite3_bind_double(statement, 11, proposedItem.copiedAt.timeIntervalSince1970)
            bind(proposedItem.sourceName, to: 12, in: statement)
            bind(proposedItem.sourceBundleIdentifier, to: 13, in: statement)
            sqlite3_bind_int(statement, 14, proposedItem.isFavorite ? 1 : 0)
            bind(proposedItem.favoriteTitle, to: 15, in: statement)
            bind(proposedItem.editedText, to: 16, in: statement)
            bind(proposedItem.ocrText, to: 17, in: statement)
            bind(proposedItem.ocrStatus.rawValue, to: 18, in: statement)
            if let ocrUpdatedAt = proposedItem.ocrUpdatedAt {
                sqlite3_bind_double(statement, 19, ocrUpdatedAt.timeIntervalSince1970)
            } else {
                sqlite3_bind_null(statement, 19)
            }
            bind(proposedItem.ocrErrorCode, to: 20, in: statement)
            try stepDone(statement)

            guard let savedItem = try item(contentHash: proposedItem.contentHash) else {
                throw ClipboardRepositoryError.sqlite(message: "Запись не найдена после сохранения")
            }
            try updateSearchIndex(for: savedItem)
            try execute("COMMIT;")
            return savedItem
        } catch {
            try? execute("ROLLBACK;")
            throw error
        }
    }

    func loadAll() throws -> [ClipboardItem] {
        let statement = try prepare("SELECT * FROM clipboard_items ORDER BY copied_at DESC;")
        defer { sqlite3_finalize(statement) }

        var items: [ClipboardItem] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            items.append(decodeItem(statement))
        }
        return items
    }

    func loadRecent(limit: Int) throws -> [ClipboardItem] {
        guard limit > 0 else { return [] }

        let statement = try prepare("SELECT * FROM clipboard_items ORDER BY copied_at DESC LIMIT ?;")
        defer { sqlite3_finalize(statement) }
        sqlite3_bind_int64(statement, 1, Int64(limit))
        return try decodeRows(statement)
    }

    func load(id: UUID) throws -> ClipboardItem? {
        try item(id: id)
    }

    func search(_ query: String, limit: Int) throws -> [ClipboardItem] {
        guard limit > 0 else { return [] }
        guard let matchQuery = ftsMatchQuery(for: query) else {
            return try loadRecent(limit: limit)
        }

        let statement = try prepare(
            """
            SELECT clipboard_items.*
            FROM clipboard_fts
            JOIN clipboard_items ON clipboard_items.id = clipboard_fts.item_id
            WHERE clipboard_fts MATCH ?
            ORDER BY clipboard_items.copied_at DESC
            LIMIT ?;
            """
        )
        defer { sqlite3_finalize(statement) }
        bind(matchQuery, to: 1, in: statement)
        sqlite3_bind_int64(statement, 2, Int64(limit))
        return try decodeRows(statement)
    }

    func updateMetadata(
        id: UUID,
        isFavorite: Bool,
        title: String?,
        editedText: String?
    ) throws {
        let statement = try prepare(
            "UPDATE clipboard_items SET is_favorite = ?, favorite_title = ?, edited_text = ? WHERE id = ?;"
        )
        defer { sqlite3_finalize(statement) }
        sqlite3_bind_int(statement, 1, isFavorite ? 1 : 0)
        bind(title, to: 2, in: statement)
        bind(editedText, to: 3, in: statement)
        bind(id.uuidString, to: 4, in: statement)
        try stepDone(statement)

        if let item = try item(id: id) {
            try updateSearchIndex(for: item)
        }
    }

    func updateOCR(
        id: UUID,
        text: String?,
        status: ClipboardOCRStatus,
        updatedAt: Date? = .now,
        errorCode: String? = nil
    ) throws {
        let normalizedText = text?.trimmingCharacters(in: .whitespacesAndNewlines)

        try execute("BEGIN IMMEDIATE TRANSACTION;")
        do {
            let statement = try prepare(
                """
                UPDATE clipboard_items
                SET ocr_text = ?, ocr_status = ?, ocr_updated_at = ?, ocr_error_code = ?
                WHERE id = ?;
                """
            )
            do {
                defer { sqlite3_finalize(statement) }
                bind(normalizedText?.isEmpty == false ? normalizedText : nil, to: 1, in: statement)
                bind(status.rawValue, to: 2, in: statement)
                if let updatedAt {
                    sqlite3_bind_double(statement, 3, updatedAt.timeIntervalSince1970)
                } else {
                    sqlite3_bind_null(statement, 3)
                }
                bind(errorCode, to: 4, in: statement)
                bind(id.uuidString, to: 5, in: statement)
                try stepDone(statement)
            }

            guard sqlite3_changes(database) > 0, let updatedItem = try item(id: id) else {
                throw ClipboardRepositoryError.itemNotFound
            }
            try updateSearchIndex(for: updatedItem)
            try execute("COMMIT;")
        } catch {
            try? execute("ROLLBACK;")
            throw error
        }
    }

    @discardableResult
    func delete(id: UUID) throws -> ClipboardItem? {
        guard let item = try item(id: id) else { return nil }
        try execute("BEGIN IMMEDIATE TRANSACTION;")
        do {
            let deleteItem = try prepare("DELETE FROM clipboard_items WHERE id = ?;")
            bind(id.uuidString, to: 1, in: deleteItem)
            try stepDone(deleteItem)
            sqlite3_finalize(deleteItem)

            let deleteIndex = try prepare("DELETE FROM clipboard_fts WHERE item_id = ?;")
            bind(id.uuidString, to: 1, in: deleteIndex)
            try stepDone(deleteIndex)
            sqlite3_finalize(deleteIndex)

            try execute("COMMIT;")
            return item
        } catch {
            try? execute("ROLLBACK;")
            throw error
        }
    }

    func clear(keepingFavorites: Bool) throws -> [ClipboardItem] {
        let allItems = try loadAll()
        let removedItems = keepingFavorites ? allItems.filter { !$0.isFavorite } : allItems
        let predicate = keepingFavorites ? "WHERE is_favorite = 0" : ""
        try execute("BEGIN IMMEDIATE TRANSACTION;")
        do {
            try execute("DELETE FROM clipboard_items \(predicate);")
            if keepingFavorites {
                try execute("DELETE FROM clipboard_fts WHERE item_id NOT IN (SELECT id FROM clipboard_items);")
            } else {
                try execute("DELETE FROM clipboard_fts;")
            }
            try execute("COMMIT;")
            try execute("PRAGMA wal_checkpoint(TRUNCATE);")
            return removedItems
        } catch {
            try? execute("ROLLBACK;")
            throw error
        }
    }

    func statistics(mediaBytes: Int64) throws -> StorageStatistics {
        let statement = try prepare("SELECT COUNT(*), MIN(created_at) FROM clipboard_items;")
        defer { sqlite3_finalize(statement) }
        guard sqlite3_step(statement) == SQLITE_ROW else { return .empty }

        let count = Int(sqlite3_column_int(statement, 0))
        let oldestTimestamp = sqlite3_column_type(statement, 1) == SQLITE_NULL
            ? nil
            : sqlite3_column_double(statement, 1)
        let databaseBytes = [databaseURL, URL(fileURLWithPath: databaseURL.path + "-wal"), URL(fileURLWithPath: databaseURL.path + "-shm")]
            .reduce(Int64(0)) { partialResult, url in
                let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
                return partialResult + ((attributes?[.size] as? NSNumber)?.int64Value ?? 0)
            }

        return StorageStatistics(
            itemCount: count,
            totalBytes: databaseBytes + mediaBytes,
            oldestItemDate: oldestTimestamp.map(Date.init(timeIntervalSince1970:))
        )
    }

    private func migrate() throws {
        try execute(
            """
            CREATE TABLE IF NOT EXISTS clipboard_items (
                id TEXT PRIMARY KEY NOT NULL,
                content_hash TEXT UNIQUE NOT NULL,
                kind TEXT NOT NULL,
                plain_text TEXT NOT NULL DEFAULT '',
                rtf_data BLOB,
                html_data BLOB,
                media_path TEXT,
                file_urls TEXT NOT NULL DEFAULT '[]',
                internal_byte_count INTEGER NOT NULL DEFAULT 0,
                created_at REAL NOT NULL,
                copied_at REAL NOT NULL,
                source_name TEXT NOT NULL,
                source_bundle_id TEXT,
                is_favorite INTEGER NOT NULL DEFAULT 0,
                favorite_title TEXT,
                edited_text TEXT,
                ocr_text TEXT,
                ocr_status TEXT NOT NULL DEFAULT 'not_applicable',
                ocr_updated_at REAL,
                ocr_error_code TEXT
            );
            CREATE INDEX IF NOT EXISTS clipboard_items_copied_at_idx
                ON clipboard_items(copied_at DESC);
            CREATE INDEX IF NOT EXISTS clipboard_items_kind_idx
                ON clipboard_items(kind);
            CREATE INDEX IF NOT EXISTS clipboard_items_source_idx
                ON clipboard_items(source_bundle_id);
            CREATE VIRTUAL TABLE IF NOT EXISTS clipboard_fts USING fts5(
                item_id UNINDEXED,
                content,
                tokenize = 'unicode61 remove_diacritics 2'
            );
            """
        )

        try addColumnIfNeeded(name: "ocr_text", definition: "TEXT")
        try addColumnIfNeeded(name: "ocr_status", definition: "TEXT NOT NULL DEFAULT 'not_applicable'")
        try addColumnIfNeeded(name: "ocr_updated_at", definition: "REAL")
        try addColumnIfNeeded(name: "ocr_error_code", definition: "TEXT")
        try execute("PRAGMA user_version = 2;")
    }

    private func updateSearchIndex(for item: ClipboardItem) throws {
        let deleteStatement = try prepare("DELETE FROM clipboard_fts WHERE item_id = ?;")
        bind(item.id.uuidString, to: 1, in: deleteStatement)
        try stepDone(deleteStatement)
        sqlite3_finalize(deleteStatement)

        let insertStatement = try prepare("INSERT INTO clipboard_fts(item_id, content) VALUES (?, ?);")
        bind(item.id.uuidString, to: 1, in: insertStatement)
        bind(item.searchableText, to: 2, in: insertStatement)
        try stepDone(insertStatement)
        sqlite3_finalize(insertStatement)
    }

    private func item(id: UUID) throws -> ClipboardItem? {
        let statement = try prepare("SELECT * FROM clipboard_items WHERE id = ? LIMIT 1;")
        defer { sqlite3_finalize(statement) }
        bind(id.uuidString, to: 1, in: statement)
        guard sqlite3_step(statement) == SQLITE_ROW else { return nil }
        return decodeItem(statement)
    }

    private func item(contentHash: String) throws -> ClipboardItem? {
        let statement = try prepare("SELECT * FROM clipboard_items WHERE content_hash = ? LIMIT 1;")
        defer { sqlite3_finalize(statement) }
        bind(contentHash, to: 1, in: statement)
        guard sqlite3_step(statement) == SQLITE_ROW else { return nil }
        return decodeItem(statement)
    }

    private func decodeItem(_ statement: OpaquePointer?) -> ClipboardItem {
        ClipboardItem(
            id: UUID(uuidString: text(statement, column: 0)) ?? UUID(),
            kind: ClipboardItemKind(rawValue: text(statement, column: 2)) ?? .text,
            contentHash: text(statement, column: 1),
            plainText: text(statement, column: 3),
            rtfData: blob(statement, column: 4),
            htmlData: blob(statement, column: 5),
            mediaPath: optionalText(statement, column: 6),
            fileURLs: decodeFileURLs(text(statement, column: 7)),
            internalByteCount: sqlite3_column_int64(statement, 8),
            createdAt: Date(timeIntervalSince1970: sqlite3_column_double(statement, 9)),
            copiedAt: Date(timeIntervalSince1970: sqlite3_column_double(statement, 10)),
            sourceName: text(statement, column: 11),
            sourceBundleIdentifier: optionalText(statement, column: 12),
            isFavorite: sqlite3_column_int(statement, 13) != 0,
            favoriteTitle: optionalText(statement, column: 14),
            editedText: optionalText(statement, column: 15),
            ocrText: optionalText(statement, column: 16),
            ocrStatus: ClipboardOCRStatus(rawValue: text(statement, column: 17)) ?? .notApplicable,
            ocrUpdatedAt: sqlite3_column_type(statement, 18) == SQLITE_NULL
                ? nil
                : Date(timeIntervalSince1970: sqlite3_column_double(statement, 18)),
            ocrErrorCode: optionalText(statement, column: 19)
        )
    }

    private func decodeRows(_ statement: OpaquePointer?) throws -> [ClipboardItem] {
        var items: [ClipboardItem] = []
        while true {
            switch sqlite3_step(statement) {
            case SQLITE_ROW:
                items.append(decodeItem(statement))
            case SQLITE_DONE:
                return items
            default:
                throw ClipboardRepositoryError.sqlite(message: currentErrorMessage)
            }
        }
    }

    private func ftsMatchQuery(for query: String) -> String? {
        let tokens = query
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .map(String.init)
            .filter { !$0.isEmpty }

        guard !tokens.isEmpty else { return nil }
        return tokens.map { token in
            let escaped = token.replacingOccurrences(of: "\"", with: "\"\"")
            return "\"\(escaped)\"*"
        }.joined(separator: " AND ")
    }

    private func addColumnIfNeeded(name: String, definition: String) throws {
        let existingColumns = try columnNames(in: "clipboard_items")
        guard !existingColumns.contains(name) else { return }
        try execute("ALTER TABLE clipboard_items ADD COLUMN \(name) \(definition);")
    }

    private func columnNames(in table: String) throws -> Set<String> {
        let statement = try prepare("PRAGMA table_info(\(table));")
        defer { sqlite3_finalize(statement) }

        var names: Set<String> = []
        while true {
            switch sqlite3_step(statement) {
            case SQLITE_ROW:
                names.insert(text(statement, column: 1))
            case SQLITE_DONE:
                return names
            default:
                throw ClipboardRepositoryError.sqlite(message: currentErrorMessage)
            }
        }
    }

    private func execute(_ sql: String) throws {
        var errorMessage: UnsafeMutablePointer<CChar>?
        guard sqlite3_exec(database, sql, nil, nil, &errorMessage) == SQLITE_OK else {
            let message = errorMessage.map { String(cString: $0) } ?? currentErrorMessage
            sqlite3_free(errorMessage)
            throw ClipboardRepositoryError.sqlite(message: message)
        }
    }

    private func prepare(_ sql: String) throws -> OpaquePointer? {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK else {
            throw ClipboardRepositoryError.sqlite(message: currentErrorMessage)
        }
        return statement
    }

    private func stepDone(_ statement: OpaquePointer?) throws {
        guard sqlite3_step(statement) == SQLITE_DONE else {
            throw ClipboardRepositoryError.sqlite(message: currentErrorMessage)
        }
    }

    private var currentErrorMessage: String {
        database.map { String(cString: sqlite3_errmsg($0)) } ?? "Неизвестная ошибка"
    }

    private func bind(_ value: String?, to index: Int32, in statement: OpaquePointer?) {
        guard let value else {
            sqlite3_bind_null(statement, index)
            return
        }
        sqlite3_bind_text(statement, index, (value as NSString).utf8String, -1, transientDestructor)
    }

    private func bind(_ value: Data?, to index: Int32, in statement: OpaquePointer?) {
        guard let value else {
            sqlite3_bind_null(statement, index)
            return
        }
        _ = value.withUnsafeBytes { buffer in
            sqlite3_bind_blob(statement, index, buffer.baseAddress, Int32(value.count), transientDestructor)
        }
    }

    private func text(_ statement: OpaquePointer?, column: Int32) -> String {
        guard let pointer = sqlite3_column_text(statement, column) else { return "" }
        return String(cString: pointer)
    }

    private func optionalText(_ statement: OpaquePointer?, column: Int32) -> String? {
        guard sqlite3_column_type(statement, column) != SQLITE_NULL else { return nil }
        return text(statement, column: column)
    }

    private func blob(_ statement: OpaquePointer?, column: Int32) -> Data? {
        guard sqlite3_column_type(statement, column) != SQLITE_NULL,
              let bytes = sqlite3_column_blob(statement, column) else { return nil }
        return Data(bytes: bytes, count: Int(sqlite3_column_bytes(statement, column)))
    }

    private var transientDestructor: sqlite3_destructor_type {
        unsafeBitCast(-1, to: sqlite3_destructor_type.self)
    }

    private func encodeFileURLs(_ urls: [URL]) -> String {
        guard let data = try? JSONEncoder().encode(urls.map(\.absoluteString)) else { return "[]" }
        return String(decoding: data, as: UTF8.self)
    }

    private func decodeFileURLs(_ value: String) -> [URL] {
        guard let data = value.data(using: .utf8),
              let strings = try? JSONDecoder().decode([String].self, from: data) else { return [] }
        return strings.compactMap(URL.init(string:))
    }
}
