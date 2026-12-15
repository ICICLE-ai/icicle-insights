import Fluent
import SQLKit
import Vapor
import VaporToOpenAPI

import struct Foundation.Date
import struct Foundation.UUID

/// Daily portal sign-in counts by source: the webhook Tapis posts to, and the public read.
///
/// Tapis counts sign-ins per source each day and posts the totals to `POST /api/logins` with the
/// sign-ins token, which belongs to no resource: the counts describe the portal as a whole.
///
/// Nothing that names a person crosses this boundary: a post carries a source's name and two
/// counts. The read folds any source with fewer than five people that day into `other`, so a
/// small institution's one user cannot be picked out on the public dashboard.
struct LoginController: RouteCollection {
  /// Below this many people on a day, a source is shown only as part of `other`.
  static let minimumNamedUsers = 5

  /// Most sources one day may carry. Tapis has a few hundred identity providers behind Globus,
  /// and only those used that day are sent.
  static let maxSources = 1000

  /// Longest source name accepted, in code points, as the database's check counts them.
  static let maxNameLength = 200

  /// Most sign-ins one source may report for a day. Far above any real day, and low enough that
  /// adding a day's sources, or two years of days, can never overflow.
  static let maxLogins = 10_000_000

  /// Oldest day accepted, in days before today: two years, which is what the one-time backfill
  /// sends. Kept apart from the read's span, which grew to ten years for All time.
  static let maxAgeDays = 731

  /// Mounts the webhook and the public series.
  func boot(routes: any RoutesBuilder) throws {
    // Only the sign-ins token, or an admin. The per-token limit counts only callers that check let
    // through. The body cap is explicit so a backfill day with many sources is never cut off by
    // Vapor's 16 KB default.
    routes.grouped("logins")
      .grouped(Require.signIns)
      .grouped(RateLimiter.perServiceToken)
      .on(.POST, body: .collect(maxSize: "1mb"), use: record)
      .openAPI(
        tags: "Logins",
        summary: "Record one day of sign-in counts by source",
        description: "Replaces whatever was stored for that day. Counts only, never identities.",
        body: .type(LoginDayReport.self),
        response: .type(LoginDayReceipt.self),
        auth: .bearer()
      )

    routes.grouped("insights").get("logins", use: series)
      .openAPI(
        tags: "Insights",
        summary: "Daily sign-ins by source kind or by source",
        query: .type(SeriesQuery.self),
        response: .type(LoginSeries.self)
      )
  }

  /// Parameters of `GET /insights/logins`.
  struct SeriesQuery: Content {
    /// First day, `YYYY-MM-DD`, UTC. Defaults to 90 days before `to`.
    var from: String?
    /// Last day, inclusive, `YYYY-MM-DD`, UTC. Defaults to today.
    var to: String?
    /// `kind` (default) or `source`.
    var groupBy: LoginGrouping?

    enum CodingKeys: String, CodingKey {
      case from, to, groupBy
    }
  }

  // MARK: - Webhook

  @Sendable
  /// Stores one day's counts, replacing that day's earlier post.
  ///
  /// Replace rather than add, so delivery can be at least once: Tapis resends the last three days
  /// every run, and a retried or repeated post leaves the same rows behind. The delete, the
  /// inserts and the reported-day mark commit together or not at all.
  func record(req: Request) async throws -> LoginDayReceipt {
    let report = try req.content.decode(LoginDayReport.self)
    let (day, counts) = try Self.validate(report, now: Date())

    // Two posts for the same new source or day can race. The loser hits a unique key, and a 409
    // tells Tapis to retry, which then succeeds against the winner's rows. Only a unique key:
    // any other constraint failure would fail the same way on every retry.
    try await conflictOnUniqueViolation("Another post for this day is in progress. Retry.") {
      try await req.db.transaction { tx in
        // Claim the day before touching its counts. The upsert locks the day's row, so a second
        // post for the same day waits here until the first commits. Its delete then sees and
        // removes the first post's rows. Deleting first let two posts with different sources
        // both survive, because a waiting delete never sees rows inserted while it waited.
        guard let sql = tx as? any SQLDatabase else {
          throw Abort(.internalServerError, reason: "Sign-ins need an SQL database.")
        }
        try await sql.raw(
          """
          INSERT INTO login_days (id, day, reported_at)
          VALUES (\(bind: UUID()), \(bind: day)::date, now())
          ON CONFLICT (day) DO UPDATE SET reported_at = excluded.reported_at
          """
        ).run()

        let sourceIDs = try await Self.sourceIDs(for: counts, on: tx)

        try await LoginSourceDaily.query(on: tx)
          .filter(\.$day == day)
          .delete()
        try await counts.map { count in
          LoginSourceDaily(
            sourceID: sourceIDs[Self.key(count.kind, count.name)]!,
            day: day,
            logins: count.logins,
            uniqueUsers: count.uniqueUsers,
          )
        }.create(on: tx)
      }
    }

    return LoginDayReceipt(
      day: UTCDay.string(from: day),
      sources: counts.count,
      logins: counts.reduce(0) { $0 + $1.logins },
    )
  }

  /// Checks a report against the rules Tapis was given, returning its day and trimmed counts.
  ///
  /// Every failure is a 400 naming the rule, so a bad cron run can be fixed from its log alone.
  /// Today is refused because it is not over: a partial count would be replaced by the next run
  /// anyway, and until then the dashboard would show a dip that never happened.
  static func validate(_ report: LoginDayReport, now: Date) throws -> (Date, [LoginSourceCount]) {
    let day = try requireDay(report.day, "day")
    let today = UTCDay.start(of: now)
    guard day < today else {
      throw Abort(.badRequest, reason: "'day' must be a completed UTC day, before today.")
    }
    let oldest = UTCDay.calendar.date(byAdding: .day, value: -maxAgeDays, to: today) ?? today
    guard day >= oldest else {
      throw Abort(.badRequest, reason: "'day' must be within the last \(maxAgeDays) days.")
    }
    guard report.sources.count <= maxSources else {
      throw Abort(.badRequest, reason: "'sources' may list at most \(maxSources) sources.")
    }

    var seen = Set<String>()
    let counts = try report.sources.map { source in
      let name = try requireNonBlank(source.name, "name")
      // Scalars, not `count`: PostgreSQL's length() counts code points, and a name with
      // combining accents passed `count` and then broke the check constraint.
      guard name.unicodeScalars.count <= maxNameLength else {
        throw Abort(.badRequest, reason: "'name' must be at most \(maxNameLength) characters.")
      }
      // Control and format characters (zero-width spaces, direction overrides) would show on
      // the public chart as a blank or a reversed name. No institution's name needs them.
      guard
        !name.unicodeScalars.contains(where: {
          $0.properties.generalCategory == .control || $0.properties.generalCategory == .format
        })
      else {
        throw Abort(.badRequest, reason: "'name' must not hold invisible or control characters.")
      }
      guard seen.insert(key(source.kind, name)).inserted else {
        throw Abort(
          .badRequest, reason: "'\(name)' appears twice as \(source.kind.rawValue). Send it once.")
      }
      guard source.logins >= 1 else {
        throw Abort(.badRequest, reason: "'logins' must be at least 1. Leave out unused sources.")
      }
      guard source.logins <= maxLogins else {
        throw Abort(.badRequest, reason: "'logins' must be at most \(maxLogins).")
      }
      guard (1...source.logins).contains(source.uniqueUsers) else {
        throw Abort(.badRequest, reason: "'uniqueUsers' must be from 1 to 'logins'.")
      }
      return LoginSourceCount(
        kind: source.kind, name: name, logins: source.logins, uniqueUsers: source.uniqueUsers)
    }
    return (day, counts)
  }

  /// The identity of a source within one report and in the lookup table.
  private static func key(_ kind: LoginSourceKind, _ name: String) -> String {
    "\(kind.rawValue):\(name)"
  }

  /// Finds or creates every source the report names, returning their identifiers by key.
  private static func sourceIDs(
    for counts: [LoginSourceCount], on db: any Database
  ) async throws -> [String: UUID] {
    guard !counts.isEmpty else { return [:] }

    var ids: [String: UUID] = [:]
    for source in try await LoginSource.query(on: db)
      .filter(\.$name ~~ counts.map(\.name))
      .all()
    {
      ids[key(source.kind, source.name)] = try source.requireID()
    }
    for count in counts where ids[key(count.kind, count.name)] == nil {
      let source = LoginSource(kind: count.kind, name: count.name)
      try await source.create(on: db)
      ids[key(count.kind, count.name)] = try source.requireID()
    }
    return ids
  }

  // MARK: - Read

  /// One aggregated row of the series query.
  private struct Row: Decodable {
    var t: String
    var grp: String
    var kind: String?
    var name: String
    var logins: Int
    var uniqueUsers: Int
  }

  @Sendable
  /// Daily sign-ins over a range, one line per kind or per named source.
  ///
  /// Google, GitHub and ORCID sign-ins are stored but left out, as everywhere visits are read.
  /// Filtering here rather than in the dashboard keeps them out of `other` too.
  ///
  /// Every group gets a point on every reported day, zero where it had nothing, so a chart can
  /// tell a quiet day from a day Tapis never sent: the latter has no point at all.
  func series(req: Request) async throws -> LoginSeries {
    let query = try req.query.decode(SeriesQuery.self)
    let grouping = query.groupBy ?? .kind
    let scope = try InsightsController.scope(
      .init(from: query.from, to: query.to, platform: nil, resourceID: nil))
    guard let sql = req.db as? any SQLDatabase else {
      throw Abort(.internalServerError, reason: "Insights need an SQL database.")
    }

    let reportedDays = try await sql.raw(
      """
      SELECT DISTINCT to_char(ld.day, 'YYYY-MM-DD') AS t
      FROM login_days ld
      WHERE ld.day BETWEEN \(bind: scope.fromDay)::date AND \(bind: scope.toDay)::date
      ORDER BY t
      """
    ).all(decodingColumn: "t", as: String.self)

    // The grouping expressions come from a closed enum, never from the request text.
    let small = "d.unique_users < \(Self.minimumNamedUsers)"
    let columns: SQLQueryString =
      switch grouping {
      case .kind:
        // Grouped again below, so a kind's whole day can be held to the threshold.
        "s.kind AS grp, s.kind AS kind, s.kind AS name"
      case .source:
        """
        CASE WHEN \(unsafeRaw: small) THEN 'other' ELSE s.kind || ':' || s.name END AS grp,
          CASE WHEN \(unsafeRaw: small) THEN NULL ELSE s.kind END AS kind,
          CASE WHEN \(unsafeRaw: small) THEN '' ELSE s.name END AS name
        """
      }

    // The outer query holds every group's day to the same threshold. Without it a kind with
    // one real source, such as TACC, showed a count of 2 that the source view folds into Other.
    let rows = try await sql.raw(
      """
      SELECT g.t,
        CASE WHEN g."uniqueUsers" < \(unsafeRaw: "\(Self.minimumNamedUsers)") THEN 'other' ELSE g.grp END AS grp,
        CASE WHEN g."uniqueUsers" < \(unsafeRaw: "\(Self.minimumNamedUsers)") THEN NULL ELSE g.kind END AS kind,
        CASE WHEN g."uniqueUsers" < \(unsafeRaw: "\(Self.minimumNamedUsers)") THEN '' ELSE g.name END AS name,
        sum(g.logins)::bigint AS logins, sum(g."uniqueUsers")::bigint AS "uniqueUsers"
      FROM (
        SELECT to_char(d.day, 'YYYY-MM-DD') AS t, \(columns),
          sum(d.logins)::bigint AS logins, sum(d.unique_users)::bigint AS "uniqueUsers"
        FROM login_source_daily d
        JOIN login_sources s ON s.id = d.source_id
        WHERE d.day BETWEEN \(bind: scope.fromDay)::date AND \(bind: scope.toDay)::date
          AND s.kind <> \(bind: LoginSourceKind.social.rawValue)
        GROUP BY 1, 2, 3, 4
      ) g
      GROUP BY 1, 2, 3, 4
      """
    ).all(decoding: Row.self)

    return LoginSeries(
      from: scope.fromDay,
      to: scope.toDay,
      groupBy: grouping,
      reportedDays: reportedDays,
      groups: Self.groups(rows, reportedDays: reportedDays),
    )
  }

  /// Arranges rows into one group per key, each with a point on every reported day.
  private static func groups(_ rows: [Row], reportedDays: [String]) -> [LoginGroup] {
    var byKey: [String: (kind: String?, name: String, days: [String: Row])] = [:]
    for row in rows {
      byKey[row.grp, default: (row.kind, row.name, [:])].days[row.t] = row
    }

    let groups = byKey.map { key, group in
      LoginGroup(
        key: key,
        name: group.name,
        kind: group.kind.flatMap(LoginSourceKind.init(rawValue:)),
        logins: group.days.values.reduce(0) { $0 + $1.logins },
        points: reportedDays.map { day in
          let row = group.days[day]
          return LoginPoint(t: day, logins: row?.logins ?? 0, uniqueUsers: row?.uniqueUsers ?? 0)
        },
      )
    }

    // Largest first, ties by key so the order never depends on hashing; `other` last, because it
    // is a remainder, not a source.
    return groups.sorted { a, b in
      if (a.key == "other") != (b.key == "other") { return b.key == "other" }
      if a.logins != b.logins { return a.logins > b.logins }
      return a.key < b.key
    }
  }
}
