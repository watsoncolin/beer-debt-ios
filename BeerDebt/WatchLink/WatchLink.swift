import Foundation

// The iPhone ↔ Apple Watch contract (spec §30, decisions §D). Pure
// Foundation, compiled into the app, the watch app, and the watch widget, so
// both ends agree on the wire format and the unit tests cover the mirror.
//
// The phone owns the books. It sends the whole ledger to the watch whenever
// it changes; the watch replays it with the same engine, so interest keeps
// posting on the wrist while the phone is out of reach. The watch never
// edits the books itself: it sends small ops (log a beer, take one back)
// and shows them on top of its mirror until the phone says it has handled
// them.

/// One thing the watch asks the phone to do to the books.
struct WatchOp: Codable, Hashable, Sendable, Identifiable {
    enum Kind: String, Codable, Sendable {
        /// A beer logged on the watch, dated `at`.
        case addBeer
        /// Take that beer off the books again (the watch's Undo).
        case removeBeer
    }

    /// Identifies the op, not the beer: the phone reports it back once handled.
    let id: UUID
    let kind: Kind
    let beerID: UUID
    /// When the beer was drunk (for `addBeer`) or taken back. Whole seconds.
    let at: Date

    init(id: UUID = UUID(), kind: Kind, beerID: UUID, at: Date) {
        self.id = id
        self.kind = kind
        self.beerID = beerID
        self.at = at.flooredToSecond
    }

    /// Whether a beer the watch logged belongs on these books. A beer dated
    /// before the books opened was logged against books that have since been
    /// written off (spec §26): a Fresh Start declared while it was still in
    /// flight. It is dropped rather than carried onto the clean books. The
    /// phone applies this rule and the watch's mirror predicts it, so the
    /// beer never flashes onto the wrist only to vanish.
    static func beer(at date: Date, landsOn ledger: Ledger) -> Bool {
        date.flooredToSecond >= ledger.booksOpenedAt
    }
}

/// What the phone sends: the books, and which ops it has dealt with.
struct WatchSnapshot: Codable, Hashable, Sendable {
    var ledger: Ledger
    /// Onboarding is finished on the phone. Until it is, the watch says so
    /// rather than showing a balance for books that aren't really open.
    var isSetUp: Bool
    /// Recent ops the phone has applied (or deliberately dropped) and written
    /// to disk. The watch stops showing an op as pending once it is here.
    var handledOpIDs: [UUID]
    /// Orders snapshots that arrive by different routes.
    var sentAt: Date

    /// How many handled op ids the phone keeps and sends. Ops arrive in
    /// order and the watch clears each the first time it sees it, so this
    /// only has to outlast a burst while the watch is out of reach.
    static let handledLimit = 200
}

enum WatchLink {
    /// Key in the application context and in a transferred file's metadata.
    static let snapshotKey = "snapshot"
    /// Key in a user-info transfer: one encoded op.
    static let opKey = "op"
    /// Key in a live message: every pending op, encoded, oldest first.
    static let opsKey = "ops"
    /// Above this the compressed snapshot goes as a file transfer: application
    /// context is meant for small payloads.
    static let contextByteLimit = 48_000

    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }()

    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()

    /// JSON, then LZFSE. A ledger is repetitive JSON and shrinks about tenfold.
    static func encode(_ snapshot: WatchSnapshot) throws -> Data {
        try (encoder.encode(snapshot) as NSData).compressed(using: .lzfse) as Data
    }

    static func decodeSnapshot(_ data: Data) throws -> WatchSnapshot {
        try decoder.decode(WatchSnapshot.self, from: (data as NSData).decompressed(using: .lzfse) as Data)
    }

    static func encode(_ op: WatchOp) throws -> Data { try encoder.encode(op) }

    static func decodeOp(_ data: Data) throws -> WatchOp { try decoder.decode(WatchOp.self, from: data) }
}

/// The watch's copy of the books: the last snapshot from the phone plus the
/// ops it has sent since and not yet seen handled. Persisted whole on the
/// watch (`WatchMirror.fileName`) so the complications read the same thing
/// the app shows.
struct WatchMirror: Codable, Hashable, Sendable {
    static let fileName = "watch-mirror.json"

    private(set) var snapshot: WatchSnapshot?
    /// Oldest first, in the order they were sent.
    private(set) var pending: [WatchOp] = []

    init(snapshot: WatchSnapshot? = nil, pending: [WatchOp] = []) {
        self.snapshot = snapshot
        self.pending = pending
    }

    var isSetUp: Bool { snapshot?.isSetUp ?? false }

    /// Something logged here hasn't reached the phone's books yet.
    var isSyncing: Bool { !pending.isEmpty }

    /// The books as the watch should show them: the phone's, with the
    /// watch's own unconfirmed ops applied in order. Nil before the phone has
    /// sent anything.
    var ledger: Ledger? {
        guard var ledger = snapshot?.ledger else { return nil }
        for op in pending {
            switch op.kind {
            case .addBeer:
                guard WatchOp.beer(at: op.at, landsOn: ledger),
                      !ledger.beers.contains(where: { $0.id == op.beerID }) else { continue }
                ledger.beers.append(BeerEntry(id: op.beerID, createdAt: op.at, recordedAt: op.at))
            case .removeBeer:
                ledger.beers.removeAll { $0.id == op.beerID }
            }
        }
        return ledger
    }

    /// Takes a snapshot from the phone. One older than the snapshot already
    /// held is ignored: a file transfer and an application context can
    /// overtake each other. Returns whether anything changed.
    @discardableResult
    mutating func receive(_ incoming: WatchSnapshot) -> Bool {
        if let snapshot, incoming.sentAt < snapshot.sentAt { return false }
        let handled = Set(incoming.handledOpIDs)
        let before = self
        snapshot = incoming
        pending.removeAll { handled.contains($0.id) }
        return self != before
    }

    /// Logs a beer drunk at `date`. Returns the op to send to the phone.
    mutating func logBeer(at date: Date) -> WatchOp {
        let op = WatchOp(kind: .addBeer, beerID: UUID(), at: date)
        pending.append(op)
        return op
    }

    /// Takes back a beer logged here. Returns the op to send to the phone.
    /// The add may already be on its way, so this is its own op rather than
    /// a retraction; the phone applies them in order.
    mutating func removeBeer(id: UUID, at date: Date) -> WatchOp {
        let op = WatchOp(kind: .removeBeer, beerID: id, at: date)
        pending.append(op)
        return op
    }
}

extension WatchMirror {
    /// Reads the watch's mirror from the App Group container, shared by the
    /// watch app and its complications. Nil if there isn't one yet.
    static func load(from directory: URL = LedgerFile.sharedDirectory) -> WatchMirror? {
        guard let data = try? Data(contentsOf: directory.appendingPathComponent(fileName)) else { return nil }
        return try? LedgerFile.decoder.decode(WatchMirror.self, from: data)
    }

    func write(to directory: URL = LedgerFile.sharedDirectory) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try LedgerFile.encoder.encode(self).write(to: directory.appendingPathComponent(Self.fileName), options: .atomic)
    }
}
