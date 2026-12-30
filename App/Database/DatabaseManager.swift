import Foundation
import GRDB
import MidgarCore

/// The app's one GRDB queue. It is safe to share because `DatabaseQueue` serializes every access and the stored
/// properties are immutable after `init`.
final class DatabaseManager: @unchecked Sendable {
    static let shared = DatabaseManager()

    let dbQueue: DatabaseQueue

    /// Set when this session's store is not the person's real one, so the tab shell can say so once
    /// at launch instead of showing a silently empty Dex. A store that could not be opened is
    /// quarantined under a backup name first and the session goes on with a fresh one; only when
    /// even that fails does the session run on memory alone, where nothing written is kept.
    private(set) var replacedStore = false

    private init() {
        var opened: DatabaseQueue?
        var quarantined = false
        for attempt in 0..<2 {
            do {
                let support = try FileManager.default.url(
                    for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
                let dir = support.appendingPathComponent("livingdex", isDirectory: true)
                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                let path = dir.appendingPathComponent("livingdex.sqlite").path
                if attempt > 0 {
                    try Self.quarantineBrokenStore(at: path)
                    quarantined = true
                }
                let queue = try DatabaseQueue(path: path)
                try Self.runMigrations(queue)
                opened = queue
                MidgarLog.info("database opened at \(path)", category: .persistence)
                break
            } catch {
                MidgarLog.error("database open attempt \(attempt) failed: \(error)", category: .persistence)
            }
        }
        if let opened {
            dbQueue = opened
            replacedStore = quarantined
        } else {
            replacedStore = true
            MidgarLog.error("database unusable, falling back to in-memory; nothing written this session is kept", category: .persistence)
            // swiftlint:disable:next force_try
            let queue = try! DatabaseQueue()
            try? Self.runMigrations(queue)
            dbQueue = queue
        }
    }

    /// Moves a store that could not be opened out of the way under a timestamped backup name, so
    /// the next attempt starts on a fresh file and nothing is deleted. The WAL and SHM sidecars go
    /// with it.
    private static func quarantineBrokenStore(at path: String) throws {
        let stamp = Int(Date().timeIntervalSince1970)
        for suffix in ["", "-wal", "-shm"] where FileManager.default.fileExists(atPath: path + suffix) {
            try FileManager.default.moveItem(atPath: path + suffix, toPath: "\(path).broken-\(stamp)\(suffix)")
        }
        MidgarLog.info("broken store quarantined under stamp \(stamp)", category: .persistence)
    }

    init(inMemoryName: String) throws {
        dbQueue = try DatabaseQueue(named: inMemoryName)
        try Self.runMigrations(dbQueue)
    }

    /// Wipe all on-device collection data — used by account deletion. Clears
    /// sightings and dex entries, resets player progression to its initial state
    /// (so XP/streaks don't survive a deletion), and removes stored capture
    /// photos from disk. Schema kept.
    func eraseAllData() throws {
        try dbQueue.write { db in
            for table in ["sightings", "dex_entries"] {
                try db.execute(sql: "DELETE FROM \(table)")
            }
            try db.execute(
                sql: """
                UPDATE player_progress
                SET totalXP = 0, currentStreak = 0, longestStreak = 0,
                    lastCatchDay = NULL, freezes = ?
                WHERE id = ?
                """,
                arguments: [PlayerProgress.initialFreezes, PlayerProgress.singletonID])
        }
        ImageStore.deleteAll()
    }

    private static func runMigrations(_ db: DatabaseQueue) throws {
        var migrator = DatabaseMigrator()
        migrator.registerMigration("v1") { db in
            try db.create(table: "sightings") { t in
                t.primaryKey("id", .text)
                t.column("speciesId", .text).notNull().indexed()
                t.column("commonName", .text).notNull()
                t.column("scientificName", .text).notNull()
                t.column("realm", .text).notNull()
                t.column("rarity", .text).notNull()
                t.column("confidence", .double).notNull()
                t.column("capturedAt", .datetime).notNull().indexed()
                t.column("latitude", .double)
                t.column("longitude", .double)
                t.column("elevationMeters", .double)
                t.column("imagePath", .text).notNull()
                t.column("pokedexEntry", .text)
            }
            try db.create(table: "dex_entries") { t in
                t.primaryKey("speciesId", .text)
                t.column("commonName", .text).notNull()
                t.column("scientificName", .text).notNull()
                t.column("realm", .text).notNull().indexed()
                t.column("rarity", .text).notNull()
                t.column("firstCaughtAt", .datetime).notNull()
                t.column("lastCaughtAt", .datetime).notNull()
                t.column("sightingCount", .integer).notNull().defaults(to: 0)
                t.column("bestImagePath", .text).notNull()
            }
        }
        migrator.registerMigration("v2_progress") { db in
            try db.create(table: "player_progress") { t in
                t.primaryKey("id", .integer)
                t.column("totalXP", .integer).notNull().defaults(to: 0)
                t.column("currentStreak", .integer).notNull().defaults(to: 0)
                t.column("longestStreak", .integer).notNull().defaults(to: 0)
                t.column("lastCatchDay", .integer)
                t.column("freezes", .integer).notNull().defaults(to: 2)
            }
            try db.execute(
                sql: "INSERT OR IGNORE INTO player_progress (id, totalXP, currentStreak, longestStreak, lastCatchDay, freezes) VALUES (?, 0, 0, 0, NULL, ?)",
                arguments: [PlayerProgress.singletonID, PlayerProgress.initialFreezes])
        }
        migrator.registerMigration("v3_species_facts") { db in
            try db.alter(table: "sightings") { t in
                t.add(column: "category", .text)
                t.add(column: "typicalSize", .text)
            }
        }
        migrator.registerMigration("v4_enriched") { db in
            try db.alter(table: "sightings") { t in
                t.add(column: "enriched", .boolean).notNull().defaults(to: false)
            }
            try db.alter(table: "dex_entries") { t in
                t.add(column: "enriched", .boolean).notNull().defaults(to: false)
            }
        }
        try migrator.migrate(db)
    }
}
