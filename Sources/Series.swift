import Foundation
import SQLite3

func validLoad(_ x: Double?) -> Double? {
  guard let x, x.isFinite, (0...100).contains(x) else { return nil }
  return x
}
struct Sample: Codable {
  let date: Date
  let values: [Double?]
  // Old JSON snapshots came from a slower timer. Never apply that tolerance to new data.
  var legacy: Bool? = nil
  var cadence: Int?
  var tolerance: Double { legacy == true ? 35 : Double(cadence ?? 2) + 2.5 }
  init(date: Date, values: [Double?], legacy: Bool? = nil, cadence: Int = 2) {
    self.cadence = cadence
    self.date = date
    self.values = (0..<3).map { $0 < values.count ? validLoad(values[$0]) : nil }
    self.legacy = legacy
  }
}
struct Series {
  struct Vertex {
    let date: Date
    let value: Double
  }
  let now: Date
  let duration: Double
  let segments: [[Vertex]]
  let peak: Double?
  let samples: [Sample]
  let index: Int
  // Each bucket retains extrema in temporal order. Missing samples always close a segment.
  init(_ points: [Sample], index: Int, now: Date, duration: Double, columns: Int = 360) {
    self.now = now
    self.duration = duration
    self.index = index
    samples = points
    var ranges = [[Vertex]]()
    var segment = [Vertex]()
    var high: Vertex?
    var low: Vertex?
    var prev: Sample?
    var maximum: Double?
    var bucket = -1
    func emit() {
      guard let lo = low, let hi = high else { return }
      if lo.date <= hi.date {
        if segment.last?.date != lo.date { segment.append(lo) }
        if hi.date != lo.date { segment.append(hi) }
      } else {
        if segment.last?.date != hi.date { segment.append(hi) }
        segment.append(lo)
      }
      high = nil
      low = nil
    }
    func finish() {
      emit()
      if let prev, let v = prev.values[index], segment.last?.date != prev.date {
        segment.append(Vertex(date: prev.date, value: v))
      }
      if !segment.isEmpty {
        ranges.append(segment)
        segment = []
      }
      prev = nil
    }
    for point in points {
      let age = now.timeIntervalSince(point.date)
      guard (0...duration).contains(age) else { continue }
      guard let value = point.values[index] else {
        finish()
        continue
      }
      if let last = prev,
        point.date.timeIntervalSince(last.date)
          > (last.legacy == true && point.legacy == true ? 35 : point.tolerance)
      {
        finish()
      }
      let vertex = Vertex(date: point.date, value: value)
      let bin = Int(age * Double(columns) / duration)
      if bin != bucket {
        emit()
        bucket = bin
      }
      if prev == nil { segment.append(vertex) }
      if value >= (high?.value ?? -1) { high = vertex }
      if value < (low?.value ?? 101) { low = vertex }
      maximum = max(maximum ?? 0, value)
      prev = point
    }
    finish()
    segments = ranges
    peak = maximum
  }
  func fraction(_ date: Date) -> Double { 1 - now.timeIntervalSince(date) / duration }
  func nearest(_ fraction: Double) -> Sample? {
    let date = now.addingTimeInterval((fraction - 1) * duration)
    var l = 0
    var h = samples.count
    while l < h {
      let m = (l + h) / 2
      if samples[m].date < date { l = m + 1 } else { h = m }
    }
    guard
      let hit = samples[max(0, l - 1)..<min(samples.count, l + 1)].min(by: {
        abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date))
      }),
      abs(hit.date.timeIntervalSince(date))
        <= (hit.legacy == true ? 17.5 : Double(hit.cadence ?? 2) / 2 + 0.25),
      (0...duration).contains(now.timeIntervalSince(hit.date))
    else { return nil }
    return hit
  }
}

final class History {
  private(set) var points = [Sample]()
  private var db: OpaquePointer?
  private var pending = [Sample]()
  private let url: URL
  private let readOnly: Bool
  private(set) var failed = false
  enum Failure: Error { case storage }
  init(_ file: URL, now: Date = Date(), readOnly: Bool = false) {
    self.readOnly = readOnly
    url = file.deletingPathExtension().appendingPathExtension("sqlite3")
    if FileManager.default.fileExists(atPath: file.path) {
      // Legacy imports are bounded to avoid excessive allocations or following a
      // user-replaced symlink. 10 h at the old 2 s cadence is well below 16 MiB.
      if file.resolvingSymlinksInPath().path == file.standardizedFileURL.path,
        let meta = try? file.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]),
        meta.isRegularFile == true, let bytes = meta.fileSize, bytes >= 0, bytes <= 16 * 1024 * 1024,
        let data = try? Data(contentsOf: file), data.count <= 16 * 1024 * 1024,
        let old = try? JSONDecoder().decode([Sample].self, from: data) {
        points = Array(old.filter {
          $0.values.count == 3 && (0...36000).contains(now.timeIntervalSince($0.date))
        }
        .map { Sample(date: $0.date, values: $0.values, legacy: true) }
        .sorted { $0.date < $1.date }.suffix(20_000))
      } else {
        failed = true
      }
    }
    if readOnly && !FileManager.default.fileExists(atPath: url.path) { return }
    do {
      try open(readOnly)
      let hasCadence =
        sqlite3_table_column_metadata(db, nil, "samples", "cadence", nil, nil, nil, nil, nil)
        == SQLITE_OK
      let query = try prepare(
        "SELECT t,c,g,m,cadence FROM (SELECT t,c,g,m," + (hasCadence ? "cadence" : "2 AS cadence")
          + " FROM samples WHERE t BETWEEN ? AND ? ORDER BY t DESC LIMIT 20000) ORDER BY t")
      defer { sqlite3_finalize(query) }
      sqlite3_bind_double(query, 1, now.timeIntervalSinceReferenceDate - 36000)
      sqlite3_bind_double(query, 2, now.timeIntervalSinceReferenceDate)
      var first = true
      while true {
        let rc = sqlite3_step(query)
        if rc == SQLITE_DONE { break }
        guard rc == SQLITE_ROW else { throw Failure.storage }
        let date = Date(timeIntervalSinceReferenceDate: sqlite3_column_double(query, 0))
        if first {
          points.removeAll { $0.date >= date }
          first = false
        }
        let values: [Double?] = (1...3).map { i in
          sqlite3_column_type(query, Int32(i)) == SQLITE_NULL
            ? nil : sqlite3_column_double(query, Int32(i))
        }
        let seconds = Int(sqlite3_column_int(query, 4))
        points.append(
          Sample(date: date, values: values, cadence: (2...10).contains(seconds) ? seconds : 2))
      }
    } catch { failed = true }
  }
  deinit { sqlite3_close(db) }
  private func open(_ readOnly: Bool) throws {
    guard url.resolvingSymlinksInPath().path == url.standardizedFileURL.path else { throw Failure.storage }
    if !readOnly {
      try FileManager.default.createDirectory(
        at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    }
    let flags = (readOnly ? SQLITE_OPEN_READONLY : SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE) | SQLITE_OPEN_NOFOLLOW
    guard sqlite3_open_v2(url.path, &db, flags, nil) == SQLITE_OK else {
      sqlite3_close(db)
      db = nil
      throw Failure.storage
    }
    sqlite3_busy_timeout(db, 300)
    if !readOnly {
      try exec(
        "CREATE TABLE IF NOT EXISTS samples(t REAL PRIMARY KEY, c REAL, g REAL, m REAL, cadence INTEGER DEFAULT 2) WITHOUT ROWID"
      )
      if sqlite3_table_column_metadata(db, nil, "samples", "cadence", nil, nil, nil, nil, nil)
        != SQLITE_OK
      {
        try exec("ALTER TABLE samples ADD COLUMN cadence INTEGER DEFAULT 2")
      }
    }
  }
  private func exec(_ sql: String) throws {
    guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else { throw Failure.storage }
  }
  private func prepare(_ sql: String) throws -> OpaquePointer {
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
      throw Failure.storage
    }
    return stmt
  }
  func append(_ point: Sample) {
    let cutoff = point.date.addingTimeInterval(-36000)
    if let first = points.first, first.date < cutoff { points.removeAll { $0.date < cutoff } }
    while let last = points.last, last.date >= point.date { points.removeLast() }
    pending.removeAll { $0.date >= point.date || $0.date < cutoff }
    points.append(point)
    if readOnly { return }
    pending.append(point)
    if pending.count >= 15
      || point.date.timeIntervalSince(pending.first!.date) + Double(point.cadence ?? 2) >= 30
    {
      flush()
    }
  }
  func flush() {
    guard let end = pending.last?.date.timeIntervalSinceReferenceDate else { return }
    do {
      if db == nil { try open(false) }
      try exec("BEGIN IMMEDIATE")
      let trim = try prepare("DELETE FROM samples WHERE t < ? OR t > ?")
      defer { sqlite3_finalize(trim) }
      sqlite3_bind_double(trim, 1, end - 36000)
      sqlite3_bind_double(trim, 2, end)
      guard sqlite3_step(trim) == SQLITE_DONE else { throw Failure.storage }
      let insert = try prepare("INSERT OR REPLACE INTO samples(t,c,g,m,cadence) VALUES(?,?,?,?,?)")
      defer { sqlite3_finalize(insert) }
      for point in pending {
        sqlite3_reset(insert)
        sqlite3_bind_double(insert, 1, point.date.timeIntervalSinceReferenceDate)
        for (i, v) in point.values.enumerated() {
          if let v {
            sqlite3_bind_double(insert, Int32(i + 2), v)
          } else {
            sqlite3_bind_null(insert, Int32(i + 2))
          }
        }
        sqlite3_bind_int(insert, 5, Int32(point.cadence ?? 2))
        guard sqlite3_step(insert) == SQLITE_DONE else { throw Failure.storage }
      }
      try exec("COMMIT")
      pending.removeAll()
      failed = false
    } catch {
      try? exec("ROLLBACK")
      failed = true
    }
  }
}
