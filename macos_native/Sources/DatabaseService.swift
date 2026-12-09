import Foundation
import SQLite3

private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

/// Local SQLite3 persistence layer for VideoSpaces.
final class DatabaseService {
    private var db: OpaquePointer?
    private let queue = DispatchQueue(label: "com.videospaces.sqlite", qos: .userInitiated)
    let dbPath: String
    private(set) var didMigrateVideosTable = false

    init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = appSupport.appendingPathComponent("VideoSpaces/database", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        self.dbPath = dir.appendingPathComponent("videospaces.db").path
        open()
        createSchema()
    }

    deinit {
        if let db = db {
            sqlite3_close(db)
        }
    }

    private func open() {
        if sqlite3_open(dbPath, &db) != SQLITE_OK {
            fputs("SQLite open error\n", stderr)
            return
        }
        exec("PRAGMA foreign_keys = ON;")
        exec("PRAGMA journal_mode = WAL;")
    }

    @discardableResult
    private func exec(_ sql: String) -> Bool {
        guard let db = db else { return false }
        var errMsg: UnsafeMutablePointer<CChar>?
        let rc = sqlite3_exec(db, sql, nil, nil, &errMsg)
        if rc != SQLITE_OK {
            if let errMsg = errMsg {
                fputs("SQLite error: \(String(cString: errMsg))\n", stderr)
                sqlite3_free(errMsg)
            }
            return false
        }
        return true
    }

    private func createSchema() {
        queue.sync {
            exec("""
                CREATE TABLE IF NOT EXISTS locations (
                  id INTEGER PRIMARY KEY AUTOINCREMENT,
                  name TEXT NOT NULL,
                  root_path TEXT NOT NULL UNIQUE,
                  created_at INTEGER NOT NULL,
                  last_scanned_at INTEGER
                );
                CREATE TABLE IF NOT EXISTS videos (
                  id INTEGER PRIMARY KEY AUTOINCREMENT,
                  location_id INTEGER NOT NULL,
                  file_path TEXT NOT NULL,
                  folder_path TEXT NOT NULL,
                  file_name TEXT NOT NULL,
                  extension TEXT NOT NULL,
                  size_bytes INTEGER NOT NULL DEFAULT 0,
                  duration_ms INTEGER,
                  width INTEGER,
                  height INTEGER,
                  codec TEXT,
                  thumbnail_path TEXT,
                  preview_paths_json TEXT,
                  subtitle_paths_json TEXT,
                  modified_at INTEGER,
                  indexed_at INTEGER,
                  is_favorite INTEGER NOT NULL DEFAULT 0,
                  last_played_at INTEGER,
                  play_count INTEGER NOT NULL DEFAULT 0,
                  UNIQUE(location_id, file_path),
                  FOREIGN KEY (location_id) REFERENCES locations(id) ON DELETE CASCADE
                );
                CREATE INDEX IF NOT EXISTS idx_videos_location ON videos(location_id);
                CREATE INDEX IF NOT EXISTS idx_videos_folder ON videos(folder_path);
            """)

            migrateVideosUniqueConstraintIfNeeded()
            migrateAddSubtitleColumnIfNeeded()

            exec("""
                CREATE TABLE IF NOT EXISTS tags (
                  id INTEGER PRIMARY KEY AUTOINCREMENT,
                  name TEXT NOT NULL UNIQUE,
                  color_value INTEGER NOT NULL
                );
                CREATE TABLE IF NOT EXISTS video_tags (
                  video_id INTEGER NOT NULL,
                  tag_id INTEGER NOT NULL,
                  PRIMARY KEY (video_id, tag_id),
                  FOREIGN KEY (video_id) REFERENCES videos(id) ON DELETE CASCADE,
                  FOREIGN KEY (tag_id) REFERENCES tags(id) ON DELETE CASCADE
                );
                CREATE TABLE IF NOT EXISTS settings (
                  key TEXT PRIMARY KEY,
                  value TEXT NOT NULL
                );
            """)

            // Seed default tags if table is empty
            var stmt: OpaquePointer?
            var count = 0
            if sqlite3_prepare_v2(db, "SELECT COUNT(*) FROM tags;", -1, &stmt, nil) == SQLITE_OK {
                if sqlite3_step(stmt) == SQLITE_ROW {
                    count = Int(sqlite3_column_int(stmt, 0))
                }
            }
            sqlite3_finalize(stmt)
            if count == 0 {
                let defaults: [(String, UInt32)] = [
                    ("4K / Alta calidad", 0x10B981),
                    ("Por editar", 0xF59E0B),
                    ("Proyectos", 0x3B82F6),
                    ("Personal", 0x8B5CF6)
                ]
                for (name, color) in defaults {
                    _createTagUnlocked(name: name, colorHex: color)
                }
            }
        }
    }

    /// Migrates older databases where `videos.file_path` was globally UNIQUE
    /// so nested/parent locations (e.g. `Downloads` containing `curso agentes AI`)
    /// can index the same video files without constraint failures.
    private func migrateVideosUniqueConstraintIfNeeded() {
        var stmt: OpaquePointer?
        var tableSQL = ""
        if sqlite3_prepare_v2(db, "SELECT sql FROM sqlite_master WHERE type='table' AND name='videos';", -1, &stmt, nil) == SQLITE_OK {
            if sqlite3_step(stmt) == SQLITE_ROW {
                tableSQL = colString(stmt, 0) ?? ""
            }
        }
        sqlite3_finalize(stmt)

        guard tableSQL.contains("file_path TEXT NOT NULL UNIQUE") else { return }

        exec("PRAGMA foreign_keys = OFF;")
        exec("BEGIN TRANSACTION;")
        exec("""
            CREATE TABLE videos_new (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              location_id INTEGER NOT NULL,
              file_path TEXT NOT NULL,
              folder_path TEXT NOT NULL,
              file_name TEXT NOT NULL,
              extension TEXT NOT NULL,
              size_bytes INTEGER NOT NULL DEFAULT 0,
              duration_ms INTEGER,
              width INTEGER,
              height INTEGER,
              codec TEXT,
              thumbnail_path TEXT,
              preview_paths_json TEXT,
              modified_at INTEGER,
              indexed_at INTEGER,
              is_favorite INTEGER NOT NULL DEFAULT 0,
              last_played_at INTEGER,
              play_count INTEGER NOT NULL DEFAULT 0,
              UNIQUE(location_id, file_path),
              FOREIGN KEY (location_id) REFERENCES locations(id) ON DELETE CASCADE
            );
            INSERT INTO videos_new (
              id, location_id, file_path, folder_path, file_name, extension,
              size_bytes, duration_ms, width, height, codec, thumbnail_path,
              preview_paths_json, modified_at, indexed_at, is_favorite,
              last_played_at, play_count
            )
            SELECT
              id, location_id, file_path, folder_path, file_name, extension,
              size_bytes, duration_ms, width, height, codec, thumbnail_path,
              preview_paths_json, modified_at, indexed_at, is_favorite,
              last_played_at, play_count
            FROM videos;
            DROP TABLE videos;
            ALTER TABLE videos_new RENAME TO videos;
            CREATE INDEX IF NOT EXISTS idx_videos_location ON videos(location_id);
            CREATE INDEX IF NOT EXISTS idx_videos_folder ON videos(folder_path);
        """)
        exec("COMMIT;")
        exec("PRAGMA foreign_keys = ON;")
        didMigrateVideosTable = true

        // Backfill any parent location (e.g. Downloads) that had 0 videos due to the old
        // global UNIQUE(file_path) constraint using already-indexed child videos.
        exec("""
            INSERT OR IGNORE INTO videos (
              location_id, file_path, folder_path, file_name, extension,
              size_bytes, duration_ms, width, height, codec, thumbnail_path,
              preview_paths_json, modified_at, indexed_at, is_favorite,
              last_played_at, play_count
            )
            SELECT
              l.id, v.file_path, v.folder_path, v.file_name, v.extension,
              v.size_bytes, v.duration_ms, v.width, v.height, v.codec, v.thumbnail_path,
              v.preview_paths_json, v.modified_at, v.indexed_at, v.is_favorite,
              v.last_played_at, v.play_count
            FROM locations l
            JOIN videos v
              ON v.file_path LIKE (CASE WHEN substr(l.root_path, -1) = '/' THEN l.root_path ELSE l.root_path || '/' END) || '%'
            WHERE NOT EXISTS (SELECT 1 FROM videos ev WHERE ev.location_id = l.id);
        """)
    }

    private func migrateAddSubtitleColumnIfNeeded() {
        var stmt: OpaquePointer?
        var hasCol = false
        if sqlite3_prepare_v2(db, "PRAGMA table_info(videos);", -1, &stmt, nil) == SQLITE_OK {
            while sqlite3_step(stmt) == SQLITE_ROW {
                if colString(stmt, 1) == "subtitle_paths_json" {
                    hasCol = true
                    break
                }
            }
        }
        sqlite3_finalize(stmt)
        if !hasCol {
            exec("ALTER TABLE videos ADD COLUMN subtitle_paths_json TEXT;")
        }
    }

    // MARK: - Helpers

    private func colString(_ stmt: OpaquePointer?, _ idx: Int32) -> String? {
        guard sqlite3_column_type(stmt, idx) != SQLITE_NULL,
              let ptr = sqlite3_column_text(stmt, idx) else { return nil }
        return String(cString: ptr)
    }

    private func colInt64(_ stmt: OpaquePointer?, _ idx: Int32) -> Int64? {
        guard sqlite3_column_type(stmt, idx) != SQLITE_NULL else { return nil }
        return sqlite3_column_int64(stmt, idx)
    }

    private func colInt(_ stmt: OpaquePointer?, _ idx: Int32) -> Int? {
        guard sqlite3_column_type(stmt, idx) != SQLITE_NULL else { return nil }
        return Int(sqlite3_column_int(stmt, idx))
    }

    private func bindText(_ stmt: OpaquePointer?, _ idx: Int32, _ value: String?) {
        if let v = value {
            sqlite3_bind_text(stmt, idx, (v as NSString).utf8String, -1, SQLITE_TRANSIENT)
        } else {
            sqlite3_bind_null(stmt, idx)
        }
    }

    private func bindInt64(_ stmt: OpaquePointer?, _ idx: Int32, _ value: Int64?) {
        if let v = value {
            sqlite3_bind_int64(stmt, idx, v)
        } else {
            sqlite3_bind_null(stmt, idx)
        }
    }

    // MARK: - Locations

    func getLocations() -> [ScannedLocation] {
        queue.sync {
            var list: [ScannedLocation] = []
            let sql = """
                SELECT l.id, l.name, l.root_path, l.created_at, l.last_scanned_at,
                       COUNT(v.id) AS video_count, COALESCE(SUM(v.size_bytes), 0) AS total_size,
                       COALESCE(SUM(v.duration_ms), 0) AS total_duration
                FROM locations l
                LEFT JOIN videos v ON v.location_id = l.id
                GROUP BY l.id
                ORDER BY l.created_at ASC;
            """
            var stmt: OpaquePointer?
            if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
                while sqlite3_step(stmt) == SQLITE_ROW {
                    let loc = ScannedLocation(
                        id: sqlite3_column_int64(stmt, 0),
                        name: colString(stmt, 1) ?? "",
                        rootPath: colString(stmt, 2) ?? "",
                        createdAtMs: sqlite3_column_int64(stmt, 3),
                        lastScannedAtMs: colInt64(stmt, 4),
                        isConnected: true,
                        videoCount: Int(sqlite3_column_int(stmt, 5)),
                        totalSizeBytes: sqlite3_column_int64(stmt, 6),
                        totalDurationMs: sqlite3_column_int64(stmt, 7)
                    )
                    list.append(loc)
                }
            }
            sqlite3_finalize(stmt)
            return list
        }
    }

    func upsertLocation(name: String, rootPath: String) -> ScannedLocation {
        queue.sync {
            let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
            var stmt: OpaquePointer?
            if sqlite3_prepare_v2(db, "SELECT id, created_at FROM locations WHERE root_path = ? LIMIT 1;", -1, &stmt, nil) == SQLITE_OK {
                bindText(stmt, 1, rootPath)
                if sqlite3_step(stmt) == SQLITE_ROW {
                    let id = sqlite3_column_int64(stmt, 0)
                    let createdAt = sqlite3_column_int64(stmt, 1)
                    sqlite3_finalize(stmt)

                    var upd: OpaquePointer?
                    if sqlite3_prepare_v2(db, "UPDATE locations SET name = ?, last_scanned_at = ? WHERE id = ?;", -1, &upd, nil) == SQLITE_OK {
                        bindText(upd, 1, name)
                        sqlite3_bind_int64(upd, 2, nowMs)
                        sqlite3_bind_int64(upd, 3, id)
                        sqlite3_step(upd)
                    }
                    sqlite3_finalize(upd)
                    return ScannedLocation(id: id, name: name, rootPath: rootPath, createdAtMs: createdAt, lastScannedAtMs: nowMs)
                }
            }
            sqlite3_finalize(stmt)

            var ins: OpaquePointer?
            if sqlite3_prepare_v2(db, "INSERT INTO locations (name, root_path, created_at, last_scanned_at) VALUES (?, ?, ?, ?);", -1, &ins, nil) == SQLITE_OK {
                bindText(ins, 1, name)
                bindText(ins, 2, rootPath)
                sqlite3_bind_int64(ins, 3, nowMs)
                sqlite3_bind_int64(ins, 4, nowMs)
                sqlite3_step(ins)
            }
            sqlite3_finalize(ins)
            let newId = sqlite3_last_insert_rowid(db)
            return ScannedLocation(id: newId, name: name, rootPath: rootPath, createdAtMs: nowMs, lastScannedAtMs: nowMs)
        }
    }

    func updateLocationLastScanned(locationId: Int64) {
        queue.sync {
            let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
            var stmt: OpaquePointer?
            if sqlite3_prepare_v2(db, "UPDATE locations SET last_scanned_at = ? WHERE id = ?;", -1, &stmt, nil) == SQLITE_OK {
                sqlite3_bind_int64(stmt, 1, nowMs)
                sqlite3_bind_int64(stmt, 2, locationId)
                sqlite3_step(stmt)
            }
            sqlite3_finalize(stmt)
        }
    }

    func deleteLocation(locationId: Int64) {
        queue.sync {
            var stmt: OpaquePointer?
            if sqlite3_prepare_v2(db, "DELETE FROM locations WHERE id = ?;", -1, &stmt, nil) == SQLITE_OK {
                sqlite3_bind_int64(stmt, 1, locationId)
                sqlite3_step(stmt)
            }
            sqlite3_finalize(stmt)
        }
    }

    // MARK: - Videos

    private func loadAllVideoTagIdsUnlocked() -> [Int64: [Int64]] {
        var map: [Int64: [Int64]] = [:]
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, "SELECT video_id, tag_id FROM video_tags;", -1, &stmt, nil) == SQLITE_OK {
            while sqlite3_step(stmt) == SQLITE_ROW {
                let vid = sqlite3_column_int64(stmt, 0)
                let tid = sqlite3_column_int64(stmt, 1)
                map[vid, default: []].append(tid)
            }
        }
        sqlite3_finalize(stmt)
        return map
    }

    private func decodePreviewPaths(_ json: String?) -> [String] {
        guard let json = json, let data = json.data(using: .utf8),
              let arr = try? JSONDecoder().decode([String].self, from: data) else {
            return []
        }
        return arr
    }

    private func encodePreviewPaths(_ paths: [String]) -> String {
        guard let data = try? JSONEncoder().encode(paths),
              let str = String(data: data, encoding: .utf8) else { return "[]" }
        return str
    }

    func getAllVideos() -> [VideoItem] {
        queue.sync {
            let tagMap = loadAllVideoTagIdsUnlocked()
            var list: [VideoItem] = []
            let sql = """
                SELECT id, location_id, file_path, folder_path, file_name, extension,
                       size_bytes, duration_ms, width, height, codec, thumbnail_path,
                       preview_paths_json, modified_at, indexed_at, is_favorite,
                       last_played_at, play_count, subtitle_paths_json
                FROM videos
                ORDER BY file_name COLLATE NOCASE ASC;
            """
            var stmt: OpaquePointer?
            if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
                while sqlite3_step(stmt) == SQLITE_ROW {
                    let id = sqlite3_column_int64(stmt, 0)
                    list.append(VideoItem(
                        id: id,
                        locationId: sqlite3_column_int64(stmt, 1),
                        filePath: colString(stmt, 2) ?? "",
                        folderPath: colString(stmt, 3) ?? "",
                        fileName: colString(stmt, 4) ?? "",
                        fileExtension: colString(stmt, 5) ?? "",
                        sizeBytes: sqlite3_column_int64(stmt, 6),
                        durationMs: colInt64(stmt, 7),
                        width: colInt(stmt, 8),
                        height: colInt(stmt, 9),
                        codec: colString(stmt, 10),
                        thumbnailPath: colString(stmt, 11),
                        previewPaths: decodePreviewPaths(colString(stmt, 12)),
                        modifiedAtMs: colInt64(stmt, 13),
                        indexedAtMs: colInt64(stmt, 14),
                        isFavorite: sqlite3_column_int(stmt, 15) == 1,
                        lastPlayedAtMs: colInt64(stmt, 16),
                        playCount: Int(sqlite3_column_int(stmt, 17)),
                        tagIds: tagMap[id] ?? [],
                        subtitlePaths: decodePreviewPaths(colString(stmt, 18))
                    ))
                }
            }
            sqlite3_finalize(stmt)
            return list
        }
    }

    func syncLocationVideos(locationId: Int64, discovered: [VideoItem]) -> [VideoItem] {
        queue.sync {
            var existingByPath: [String: VideoItem] = [:]
            let selSql = """
                SELECT id, location_id, file_path, folder_path, file_name, extension,
                       size_bytes, duration_ms, width, height, codec, thumbnail_path,
                       preview_paths_json, modified_at, indexed_at, is_favorite,
                       last_played_at, play_count, subtitle_paths_json
                FROM videos WHERE location_id = ?;
            """
            var sel: OpaquePointer?
            if sqlite3_prepare_v2(db, selSql, -1, &sel, nil) == SQLITE_OK {
                sqlite3_bind_int64(sel, 1, locationId)
                while sqlite3_step(sel) == SQLITE_ROW {
                    let path = colString(sel, 2) ?? ""
                    existingByPath[path] = VideoItem(
                        id: sqlite3_column_int64(sel, 0),
                        locationId: sqlite3_column_int64(sel, 1),
                        filePath: path,
                        folderPath: colString(sel, 3) ?? "",
                        fileName: colString(sel, 4) ?? "",
                        fileExtension: colString(sel, 5) ?? "",
                        sizeBytes: sqlite3_column_int64(sel, 6),
                        durationMs: colInt64(sel, 7),
                        width: colInt(sel, 8),
                        height: colInt(sel, 9),
                        codec: colString(sel, 10),
                        thumbnailPath: colString(sel, 11),
                        previewPaths: decodePreviewPaths(colString(sel, 12)),
                        modifiedAtMs: colInt64(sel, 13),
                        indexedAtMs: colInt64(sel, 14),
                        isFavorite: sqlite3_column_int(sel, 15) == 1,
                        lastPlayedAtMs: colInt64(sel, 16),
                        playCount: Int(sqlite3_column_int(sel, 17)),
                        tagIds: [],
                        subtitlePaths: decodePreviewPaths(colString(sel, 18))
                    )
                }
            }
            sqlite3_finalize(sel)

            exec("BEGIN TRANSACTION;")
            var discoveredPaths = Set<String>()
            var result: [VideoItem] = []
            let nowMs = Int64(Date().timeIntervalSince1970 * 1000)

            for item in discovered {
                discoveredPaths.insert(item.filePath)
                if let existing = existingByPath[item.filePath] {
                    let changed = existing.sizeBytes != item.sizeBytes || existing.modifiedAtMs != item.modifiedAtMs
                    var merged = existing
                    merged.folderPath = item.folderPath
                    merged.fileName = item.fileName
                    merged.fileExtension = item.fileExtension
                    merged.sizeBytes = item.sizeBytes
                    merged.modifiedAtMs = item.modifiedAtMs
                    merged.indexedAtMs = nowMs
                    merged.subtitlePaths = item.subtitlePaths
                    if changed {
                        merged.durationMs = nil
                        merged.width = nil
                        merged.height = nil
                        merged.codec = nil
                        merged.thumbnailPath = nil
                        merged.previewPaths = []
                    }

                    let updSql = """
                        UPDATE videos SET folder_path=?, file_name=?, extension=?, size_bytes=?,
                               duration_ms=?, width=?, height=?, codec=?, thumbnail_path=?,
                               preview_paths_json=?, modified_at=?, indexed_at=?, subtitle_paths_json=?
                        WHERE id=?;
                    """
                    var upd: OpaquePointer?
                    if sqlite3_prepare_v2(db, updSql, -1, &upd, nil) == SQLITE_OK {
                        bindText(upd, 1, merged.folderPath)
                        bindText(upd, 2, merged.fileName)
                        bindText(upd, 3, merged.fileExtension)
                        sqlite3_bind_int64(upd, 4, merged.sizeBytes)
                        bindInt64(upd, 5, merged.durationMs)
                        bindInt64(upd, 6, merged.width.map { Int64($0) })
                        bindInt64(upd, 7, merged.height.map { Int64($0) })
                        bindText(upd, 8, merged.codec)
                        bindText(upd, 9, merged.thumbnailPath)
                        bindText(upd, 10, encodePreviewPaths(merged.previewPaths))
                        bindInt64(upd, 11, merged.modifiedAtMs)
                        sqlite3_bind_int64(upd, 12, nowMs)
                        bindText(upd, 13, encodePreviewPaths(merged.subtitlePaths))
                        sqlite3_bind_int64(upd, 14, merged.id)
                        sqlite3_step(upd)
                    }
                    sqlite3_finalize(upd)
                    result.append(merged)
                } else {
                    // Reuse cached metadata/thumbnail if another location already indexed this exact file.
                    var copiedDuration: Int64?
                    var copiedWidth: Int?
                    var copiedHeight: Int?
                    var copiedCodec: String?
                    var copiedThumb: String?
                    var copiedPreviews: [String] = []
                    var copiedFav = false
                    var copiedPlayed: Int64?
                    var copiedPlayCount = 0

                    var lookup: OpaquePointer?
                    let lookSql = """
                        SELECT duration_ms, width, height, codec, thumbnail_path,
                               preview_paths_json, is_favorite, last_played_at, play_count
                        FROM videos WHERE file_path = ? LIMIT 1;
                    """
                    if sqlite3_prepare_v2(db, lookSql, -1, &lookup, nil) == SQLITE_OK {
                        bindText(lookup, 1, item.filePath)
                        if sqlite3_step(lookup) == SQLITE_ROW {
                            copiedDuration = colInt64(lookup, 0)
                            copiedWidth = colInt(lookup, 1)
                            copiedHeight = colInt(lookup, 2)
                            copiedCodec = colString(lookup, 3)
                            copiedThumb = colString(lookup, 4)
                            copiedPreviews = decodePreviewPaths(colString(lookup, 5))
                            copiedFav = sqlite3_column_int(lookup, 6) == 1
                            copiedPlayed = colInt64(lookup, 7)
                            copiedPlayCount = Int(sqlite3_column_int(lookup, 8))
                        }
                    }
                    sqlite3_finalize(lookup)

                    let insSql = """
                        INSERT INTO videos (location_id, file_path, folder_path, file_name, extension,
                               size_bytes, duration_ms, width, height, codec, thumbnail_path,
                               preview_paths_json, modified_at, indexed_at, is_favorite, last_played_at, play_count, subtitle_paths_json)
                        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
                    """
                    var ins: OpaquePointer?
                    if sqlite3_prepare_v2(db, insSql, -1, &ins, nil) == SQLITE_OK {
                        sqlite3_bind_int64(ins, 1, locationId)
                        bindText(ins, 2, item.filePath)
                        bindText(ins, 3, item.folderPath)
                        bindText(ins, 4, item.fileName)
                        bindText(ins, 5, item.fileExtension)
                        sqlite3_bind_int64(ins, 6, item.sizeBytes)
                        bindInt64(ins, 7, copiedDuration)
                        bindInt64(ins, 8, copiedWidth.map { Int64($0) })
                        bindInt64(ins, 9, copiedHeight.map { Int64($0) })
                        bindText(ins, 10, copiedCodec)
                        bindText(ins, 11, copiedThumb)
                        bindText(ins, 12, encodePreviewPaths(copiedPreviews))
                        bindInt64(ins, 13, item.modifiedAtMs)
                        sqlite3_bind_int64(ins, 14, nowMs)
                        sqlite3_bind_int(ins, 15, copiedFav ? 1 : 0)
                        bindInt64(ins, 16, copiedPlayed)
                        sqlite3_bind_int(ins, 17, Int32(copiedPlayCount))
                        bindText(ins, 18, encodePreviewPaths(item.subtitlePaths))
                        sqlite3_step(ins)
                    }
                    sqlite3_finalize(ins)
                    var inserted = item
                    inserted.id = sqlite3_last_insert_rowid(db)
                    inserted.durationMs = copiedDuration
                    inserted.width = copiedWidth
                    inserted.height = copiedHeight
                    inserted.codec = copiedCodec
                    inserted.thumbnailPath = copiedThumb
                    inserted.previewPaths = copiedPreviews
                    inserted.isFavorite = copiedFav
                    inserted.lastPlayedAtMs = copiedPlayed
                    inserted.playCount = copiedPlayCount
                    inserted.indexedAtMs = nowMs
                    result.append(inserted)
                }
            }

            // Delete removed files from DB
            for (path, existing) in existingByPath where !discoveredPaths.contains(path) {
                var del: OpaquePointer?
                if sqlite3_prepare_v2(db, "DELETE FROM videos WHERE id = ?;", -1, &del, nil) == SQLITE_OK {
                    sqlite3_bind_int64(del, 1, existing.id)
                    sqlite3_step(del)
                }
                sqlite3_finalize(del)
            }

            exec("COMMIT;")
            return result
        }
    }

    func updateVideoMetadata(
        videoId: Int64,
        durationMs: Int64?,
        width: Int?,
        height: Int?,
        codec: String?,
        thumbnailPath: String?,
        previewPaths: [String],
        subtitlePaths: [String]
    ) {
        queue.sync {
            let sql = """
                UPDATE videos
                SET duration_ms = COALESCE(?, duration_ms),
                    width = COALESCE(?, width),
                    height = COALESCE(?, height),
                    codec = COALESCE(?, codec),
                    thumbnail_path = COALESCE(?, thumbnail_path),
                    preview_paths_json = ?,
                    subtitle_paths_json = ?
                WHERE id = ?;
            """
            var stmt: OpaquePointer?
            if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
                bindInt64(stmt, 1, durationMs)
                bindInt64(stmt, 2, width.map { Int64($0) })
                bindInt64(stmt, 3, height.map { Int64($0) })
                bindText(stmt, 4, codec)
                bindText(stmt, 5, thumbnailPath)
                bindText(stmt, 6, encodePreviewPaths(previewPaths))
                bindText(stmt, 7, encodePreviewPaths(subtitlePaths))
                sqlite3_bind_int64(stmt, 8, videoId)
                sqlite3_step(stmt)
            }
            sqlite3_finalize(stmt)
        }
    }

    func setFavorite(videoId: Int64, isFavorite: Bool) {
        queue.sync {
            var stmt: OpaquePointer?
            let sql = "UPDATE videos SET is_favorite = ? WHERE file_path = (SELECT file_path FROM videos WHERE id = ?);"
            if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
                sqlite3_bind_int(stmt, 1, isFavorite ? 1 : 0)
                sqlite3_bind_int64(stmt, 2, videoId)
                sqlite3_step(stmt)
            }
            sqlite3_finalize(stmt)
        }
    }

    func recordPlayed(videoId: Int64) {
        queue.sync {
            let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
            var stmt: OpaquePointer?
            let sql = "UPDATE videos SET last_played_at = ?, play_count = play_count + 1 WHERE file_path = (SELECT file_path FROM videos WHERE id = ?);"
            if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
                sqlite3_bind_int64(stmt, 1, nowMs)
                sqlite3_bind_int64(stmt, 2, videoId)
                sqlite3_step(stmt)
            }
            sqlite3_finalize(stmt)
        }
    }

    func clearHistory() {
        queue.sync {
            _ = exec("UPDATE videos SET last_played_at = NULL, play_count = 0;")
        }
    }

    func clearThumbnailReferences() {
        queue.sync {
            _ = exec("UPDATE videos SET thumbnail_path = NULL, preview_paths_json = '[]';")
        }
    }

    // MARK: - Tags

    func getTags() -> [VideoTag] {
        queue.sync {
            var list: [VideoTag] = []
            var stmt: OpaquePointer?
            if sqlite3_prepare_v2(db, "SELECT id, name, color_value FROM tags ORDER BY name COLLATE NOCASE ASC;", -1, &stmt, nil) == SQLITE_OK {
                while sqlite3_step(stmt) == SQLITE_ROW {
                    list.append(VideoTag(
                        id: sqlite3_column_int64(stmt, 0),
                        name: colString(stmt, 1) ?? "",
                        colorHex: UInt32(truncatingIfNeeded: sqlite3_column_int64(stmt, 2)) & 0xFFFFFF
                    ))
                }
            }
            sqlite3_finalize(stmt)
            return list
        }
    }

    @discardableResult
    private func _createTagUnlocked(name: String, colorHex: UInt32) -> VideoTag {
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, "INSERT OR IGNORE INTO tags (name, color_value) VALUES (?, ?);", -1, &stmt, nil) == SQLITE_OK {
            bindText(stmt, 1, name.trimmingCharacters(in: .whitespacesAndNewlines))
            sqlite3_bind_int64(stmt, 2, Int64(colorHex))
            sqlite3_step(stmt)
        }
        sqlite3_finalize(stmt)
        return VideoTag(id: sqlite3_last_insert_rowid(db), name: name, colorHex: colorHex)
    }

    func createTag(name: String, colorHex: UInt32) -> VideoTag {
        queue.sync { _createTagUnlocked(name: name, colorHex: colorHex) }
    }

    func deleteTag(tagId: Int64) {
        queue.sync {
            var stmt: OpaquePointer?
            if sqlite3_prepare_v2(db, "DELETE FROM tags WHERE id = ?;", -1, &stmt, nil) == SQLITE_OK {
                sqlite3_bind_int64(stmt, 1, tagId)
                sqlite3_step(stmt)
            }
            sqlite3_finalize(stmt)
        }
    }

    func setVideoTags(videoId: Int64, tagIds: [Int64]) {
        queue.sync {
            exec("BEGIN TRANSACTION;")
            var del: OpaquePointer?
            if sqlite3_prepare_v2(db, "DELETE FROM video_tags WHERE video_id = ?;", -1, &del, nil) == SQLITE_OK {
                sqlite3_bind_int64(del, 1, videoId)
                sqlite3_step(del)
            }
            sqlite3_finalize(del)

            for tid in tagIds {
                var ins: OpaquePointer?
                if sqlite3_prepare_v2(db, "INSERT OR IGNORE INTO video_tags (video_id, tag_id) VALUES (?, ?);", -1, &ins, nil) == SQLITE_OK {
                    sqlite3_bind_int64(ins, 1, videoId)
                    sqlite3_bind_int64(ins, 2, tid)
                    sqlite3_step(ins)
                }
                sqlite3_finalize(ins)
            }
            exec("COMMIT;")
        }
    }

    // MARK: - Settings

    func loadSettings() -> AppSettings {
        queue.sync {
            var map: [String: String] = [:]
            var stmt: OpaquePointer?
            if sqlite3_prepare_v2(db, "SELECT key, value FROM settings;", -1, &stmt, nil) == SQLITE_OK {
                while sqlite3_step(stmt) == SQLITE_ROW {
                    if let k = colString(stmt, 0), let v = colString(stmt, 1) {
                        map[k] = v
                    }
                }
            }
            sqlite3_finalize(stmt)

            return AppSettings(
                darkMode: map["dark_mode"] == "true",
                playerPreference: PlayerPreference(rawValue: map["player_preference"] ?? "") ?? .integrated,
                defaultPerspective: ViewPerspective(rawValue: map["default_perspective"] ?? "") ?? .grid,
                hoverScrubbingEnabled: map["hover_scrubbing"] != "false",
                includeSubfoldersInView: map["include_subfolders_v2"] == "true",
                closePlayerOnQueueEnd: map["close_player_on_queue_end"] != "false"
            )
        }
    }

    func saveSettings(_ s: AppSettings) {
        queue.sync {
            let pairs: [(String, String)] = [
                ("dark_mode", s.darkMode ? "true" : "false"),
                ("player_preference", s.playerPreference.rawValue),
                ("default_perspective", s.defaultPerspective.rawValue),
                ("hover_scrubbing", s.hoverScrubbingEnabled ? "true" : "false"),
                ("include_subfolders_v2", s.includeSubfoldersInView ? "true" : "false"),
                ("close_player_on_queue_end", s.closePlayerOnQueueEnd ? "true" : "false")
            ]
            exec("BEGIN TRANSACTION;")
            for (k, v) in pairs {
                var stmt: OpaquePointer?
                if sqlite3_prepare_v2(db, "INSERT OR REPLACE INTO settings (key, value) VALUES (?, ?);", -1, &stmt, nil) == SQLITE_OK {
                    bindText(stmt, 1, k)
                    bindText(stmt, 2, v)
                    sqlite3_step(stmt)
                }
                sqlite3_finalize(stmt)
            }
            exec("COMMIT;")
        }
    }
}
