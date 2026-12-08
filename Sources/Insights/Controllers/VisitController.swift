import Crypto
import Fluent
import Redis
import SQLKit
import Vapor
import VaporToOpenAPI

import struct Foundation.Data
import struct Foundation.Date
import struct Foundation.URL
import struct Foundation.UUID

/// Service visits from the ICICLE portal: the beacon browsers post to, its public read, and the
/// administrators' list of services it accepts.
///
/// A browser cannot keep a secret, so no token is handed out for this. A visit is trusted as far
/// as what the browser already carries can prove:
///
/// - A Tapis token, checked by `TapisAuthenticator`, makes it a signed-in visit. Counted once
///   per user, service, event and day, so a scripted account adds at most what one real visit
///   would.
/// - Without one, only a public service accepts it, counted once per network address. That
///   figure can be inflated and is kept apart from the signed-in one everywhere.
///
/// Every visit must also come from a listed `Origin`, which stops other websites from posting
/// through their visitors' browsers. It does not stop scripts, which is why it is a filter and
/// not the guard. Nothing a caller sends is stored as text: the service must be on the list and
/// the event is one of two values.
struct VisitController: RouteCollection {
  /// How long a day's key and its "already counted" marks live in Valkey. Two days covers a
  /// request that straddles midnight; after that nothing can link a visitor across days.
  static let dedupeLifetime = 2 * 24 * 60 * 60

  /// Mounts the beacon, its read and the service list.
  func boot(routes: any RoutesBuilder) throws {
    routes.on(.POST, "visits", body: .collect(maxSize: "1kb"), use: record)
      .openAPI(
        tags: "Visits",
        summary: "Count one visit to a portal service",
        description:
          "Signed in with a Tapis token, or anonymous for public services. Counted at most once "
          + "per visitor, service, event and day.",
        body: .type(VisitReport.self),
        statusCode: 204,
        auth: .bearer()
      )

    routes.grouped("insights").get("visits", use: series)
      .openAPI(
        tags: "Insights",
        summary: "Daily visits per portal service",
        query: .type(SeriesQuery.self),
        response: .type(VisitSeries.self)
      )

    let services = routes.grouped("portal-services")
    services.get(use: index)
      .openAPI(
        tags: "Visits",
        summary: "List the services visits may name",
        response: .type([PortalService.Public].self)
      )
    services.grouped(Require.admin).get("activity", use: activity)
      .openAPI(
        tags: "Visits",
        summary: "Each service's latest visit day and today's counts",
        description:
          "Every audience, sign-in providers included: it answers whether visits arrive.",
        response: .type([PortalServiceActivity].self),
        auth: .bearer()
      )
    services.grouped(Require.admin).post(use: create)
      .openAPI(
        tags: "Visits",
        summary: "Add a portal service",
        body: .type(PortalService.Write.self),
        response: .type(PortalService.Public.self),
        statusCode: 201,
        auth: .bearer()
      )
    services.grouped(Require.admin).on(
      .POST, "import", body: .collect(maxSize: "256kb"), use: importMany
    )
    .openAPI(
      tags: "Visits",
      summary: "Add or rename many portal services by portal id",
      body: .type([PortalService.ImportEntry].self),
      response: .type(PortalServiceImport.self),
      auth: .bearer()
    )
    services.grouped(Require.admin).put(":serviceID", use: update)
      .openAPI(
        tags: "Visits",
        summary: "Replace a portal service's name, resource link and visibility",
        body: .type(PortalService.Write.self),
        response: .type(PortalService.Public.self),
        auth: .bearer()
      )
    services.grouped(Require.admin).delete(":serviceID", use: delete)
      .openAPI(
        tags: "Visits",
        summary: "Remove a portal service that has no visits",
        statusCode: 204,
        auth: .bearer()
      )
  }

  /// Parameters of `GET /insights/visits`.
  struct SeriesQuery: Content {
    /// First day, `YYYY-MM-DD`, UTC. Defaults to 90 days before `to`.
    var from: String?
    /// Last day, inclusive, `YYYY-MM-DD`, UTC. Defaults to today.
    var to: String?
    /// Only this service, by its portal id.
    var service: String?
  }

  // MARK: - Beacon

  @Sendable
  /// Counts a visit unless this visitor was already counted for it today.
  ///
  /// Always 204 for a valid visit, counted or not, so the response says nothing about who has
  /// been seen.
  func record(req: Request) async throws -> HTTPStatus {
    guard Self.originAllowed(req) else {
      throw Abort(.forbidden, reason: "Visits are accepted only from the ICICLE portal.")
    }
    let report = try req.content.decode(VisitReport.self)
    let portalID = try Self.requirePortalID(report.service)
    let event = report.event ?? .opened

    guard
      let service = try await PortalService.query(on: req.db)
        .filter(\.$portalID == portalID)
        .first()
    else {
      throw Abort(.badRequest, reason: "'\(portalID)' is not a listed portal service.")
    }

    let audience: VisitAudience
    let visitor: String
    var organization = ""
    if let user = req.auth.get(TapisUser.self) {
      audience = .signedIn
      visitor = "user:\(user.tenant):\(user.username)"
      // The username is from a verified token, so the domain is the institution's word, not
      // the caller's. Only the domain is kept.
      organization = VisitOrganization.key(forUsername: user.username)
    } else if service.isPublic,
      let address = RateLimiter.clientAddress(
        headers: req.headers, remoteAddress: req.remoteAddress)
    {
      audience = .anonymous
      visitor = "address:\(address)"
    } else {
      throw Abort(.unauthorized, reason: "Sign in to count a visit to this service.")
    }

    let serviceID = try service.requireID()
    let now = Date()
    let day = UTCDay.string(from: now)
    let prefix = req.application.visitKeyPrefix
    let fingerprint = try await Self.fingerprint(of: visitor, day: day, prefix: prefix, on: req)
    let seen = RedisKey(
      "\(prefix):seen:\(day):\(serviceID):\(event.rawValue):\(audience.rawValue):\(fingerprint)")

    // `SET NX` is the check and the claim in one step, so two tabs opening at once count once.
    let claim = try await req.redis.set(
      seen, to: "1", onCondition: .keyDoesNotExist, expiration: .seconds(Self.dedupeLifetime)
    ).get()
    guard claim == .ok else { return .noContent }

    do {
      try await Self.increment(
        serviceID: serviceID, day: day, event: event, audience: audience,
        organization: organization, on: req.db)
    } catch {
      // Give the claim back, so the visitor's retry is counted rather than lost.
      _ = try? await req.redis.delete(seen).get()
      throw error
    }
    return .noContent
  }

  /// True when the request's `Origin` is listed in `VISIT_ORIGINS`, or is this server itself.
  ///
  /// The second case is the dashboard counting its own direct visits: comparing against the
  /// host the request arrived for means no deployment has to list its own address.
  static func originAllowed(_ req: Request) -> Bool {
    guard let origin = req.headers.first(name: .origin), origin != "null" else { return false }
    if req.application.visitOrigins.contains(origin) { return true }

    guard let url = URL(string: origin), let host = url.host else { return false }
    let originHost = url.port.map { "\(host):\($0)" } ?? host
    let requestHost =
      req.headers.first(name: "X-Forwarded-Host")?.split(separator: ",").first.map {
        $0.trimmingCharacters(in: .whitespaces)
      } ?? req.headers.first(name: .host)
    return requestHost?.lowercased() == originHost.lowercased()
  }

  /// Validates a portal id's shape before it reaches a query: lowercase words joined by hyphens.
  static func requirePortalID(_ value: String) throws -> String {
    let id = value.trimmingCharacters(in: .whitespaces)
    let words = id.split(separator: "-", omittingEmptySubsequences: false)
    guard (1...64).contains(id.count),
      words.allSatisfy({ word in
        !word.isEmpty
          && word.unicodeScalars.allSatisfy {
            ("a"..."z").contains($0) || ("0"..."9").contains($0)
          }
      })
    else {
      throw Abort(
        .badRequest,
        reason: "'service' must be 1–64 lowercase letters, digits and single hyphens.")
    }
    return id
  }

  /// Longest service name, matching `portal_services_name_check`.
  static let maximumNameLength = 200

  /// Validates a service name: not blank, and within the database's limit.
  ///
  /// Counts Unicode scalars, as PostgreSQL's `length()` counts code points. Swift's `count`
  /// counts what a reader sees, so a name with combining accents passed here and then broke the
  /// check constraint, which surfaced as a 500 or as a misleading "already listed".
  static func requireServiceName(_ value: String) throws -> String {
    let name = try requireNonBlank(value, "name")
    guard name.unicodeScalars.count <= maximumNameLength else {
      throw Abort(
        .badRequest, reason: "'name' must be at most \(maximumNameLength) characters.")
    }
    return name
  }

  /// An HMAC of the visitor under today's key, so a visitor is recognisable within the day and
  /// unlinkable across days.
  ///
  /// The key is random, created by whichever replica asks first, and expires with the day's
  /// marks. Once it is gone, not even this server can tell whether yesterday's visitor came back.
  private static func fingerprint(
    of visitor: String, day: String, prefix: String, on req: Request
  ) async throws -> String {
    let keyName = RedisKey("\(prefix):key:\(day)")
    let fresh = Data(SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) })
      .base64EncodedString()
    _ = try await req.redis.set(
      keyName, to: fresh, onCondition: .keyDoesNotExist,
      expiration: .seconds(dedupeLifetime)
    ).get()
    guard let stored = try await req.redis.get(keyName, as: String.self).get(),
      let secret = Data(base64Encoded: stored)
    else {
      throw Abort(.serviceUnavailable, reason: "Visits cannot be counted right now. Retry later.")
    }

    let mac = HMAC<SHA256>.authenticationCode(
      for: Data(visitor.utf8), using: SymmetricKey(data: secret))
    return mac.map { String(format: "%02x", $0) }.joined()
  }

  /// Adds one to the day's count, creating the row on the day's first visit.
  private static func increment(
    serviceID: UUID, day: String, event: VisitEvent, audience: VisitAudience,
    organization: String, on db: any Database
  ) async throws {
    guard let sql = db as? any SQLDatabase else {
      throw Abort(.internalServerError, reason: "Visits need an SQL database.")
    }
    try await sql.raw(
      """
      INSERT INTO service_visit_daily (id, service_id, day, event, audience, organization, count)
      VALUES (\(bind: UUID()), \(bind: serviceID), \(bind: day)::date, \(bind: event.rawValue),
        \(bind: audience.rawValue), \(bind: organization), 1)
      ON CONFLICT (service_id, day, event, audience, organization)
      DO UPDATE SET count = service_visit_daily.count + 1
      """
    ).run()
  }

  // MARK: - Read

  /// One stored count, as the series query returns it.
  private struct Row: Decodable {
    var serviceID: UUID
    var t: String
    var event: String
    var audience: String
    var count: Int
  }

  @Sendable
  /// Daily visits for every listed service, or one, zero-filled from when each was listed.
  ///
  /// Sign-ins through Google, GitHub or ORCID are left out. Those options are going away, and
  /// counting them here but not by organization would make the two views disagree.
  func series(req: Request) async throws -> VisitSeries {
    let query = try req.query.decode(SeriesQuery.self)
    let scope = try InsightsController.scope(
      .init(from: query.from, to: query.to, platform: nil, resourceID: nil))

    var services = PortalService.query(on: req.db).sort(\.$name)
    if let service = query.service {
      services = services.filter(\.$portalID == (try Self.requirePortalID(service)))
    }
    let listed = try await services.all()
    guard let sql = req.db as? any SQLDatabase else {
      throw Abort(.internalServerError, reason: "Visits need an SQL database.")
    }

    let rows = try await sql.raw(
      """
      SELECT service_id AS "serviceID", to_char(day, 'YYYY-MM-DD') AS t, event, audience, count
      FROM service_visit_daily
      WHERE day BETWEEN \(bind: scope.fromDay)::date AND \(bind: scope.toDay)::date
        AND organization <> \(bind: VisitOrganization.provider)
      """
    ).all(decoding: Row.self)

    var counts: [UUID: [String: VisitCounts]] = [:]
    for row in rows {
      Self.add(row, to: &counts[row.serviceID, default: [:]][row.t, default: .zero])
    }

    let series = try listed.map { service -> VisitServiceSeries in
      let id = try service.requireID()
      let listedOn = UTCDay.start(of: service.createdAt ?? scope.from)
      let days = Self.days(from: max(scope.from, listedOn), to: scope.to)
      let points = days.map { day in VisitPoint(t: day, counts: counts[id]?[day] ?? .zero) }
      return VisitServiceSeries(
        portalID: service.portalID,
        name: service.name,
        resourceID: service.$resource.id,
        isPublic: service.isPublic,
        totals: points.reduce(.zero) { Self.sum($0, $1.counts) },
        points: points,
      )
    }

    return VisitSeries(
      from: scope.fromDay,
      to: scope.toDay,
      services: series.sorted {
        ($0.totals.openedSignedIn, $1.name) > ($1.totals.openedSignedIn, $0.name)
      },
    )
  }

  /// Every `YYYY-MM-DD` from `from` to `to`, inclusive; empty when `from` is later.
  static func days(from: Date, to: Date) -> [String] {
    var days: [String] = []
    var day = UTCDay.start(of: from)
    while day <= to {
      days.append(UTCDay.string(from: day))
      guard let next = UTCDay.calendar.date(byAdding: .day, value: 1, to: day) else { break }
      day = next
    }
    return days
  }

  private static func add(_ row: Row, to counts: inout VisitCounts) {
    switch (row.event, row.audience) {
    case ("opened", "signed_in"): counts.openedSignedIn += row.count
    case ("used", "signed_in"): counts.usedSignedIn += row.count
    case ("opened", "anonymous"): counts.openedAnonymous += row.count
    case ("used", "anonymous"): counts.usedAnonymous += row.count
    default: break
    }
  }

  private static func sum(_ a: VisitCounts, _ b: VisitCounts) -> VisitCounts {
    VisitCounts(
      openedSignedIn: a.openedSignedIn + b.openedSignedIn,
      usedSignedIn: a.usedSignedIn + b.usedSignedIn,
      openedAnonymous: a.openedAnonymous + b.openedAnonymous,
      usedAnonymous: a.usedAnonymous + b.usedAnonymous,
    )
  }

  // MARK: - Service list

  @Sendable
  /// Whether visits are reaching each service: its latest day with any visit, and today's counts.
  ///
  /// For the console during a rollout, where the question is "is the beacon wired up", not "how
  /// popular is it". So it counts every audience, including Google, GitHub and ORCID sign-ins that
  /// the public figures leave out. Admin only: a day-level timestamp per service is more than the
  /// public pages show.
  func activity(req: Request) async throws -> [PortalServiceActivity] {
    guard let sql = req.db as? any SQLDatabase else {
      throw Abort(.internalServerError, reason: "Visits need an SQL database.")
    }
    let today = UTCDay.string(from: Date())
    return try await sql.raw(
      """
      SELECT s.portal_id AS "portalID",
        to_char(max(d.day), 'YYYY-MM-DD') AS "lastVisitDay",
        coalesce(sum(d.count) FILTER (
          WHERE d.day = \(bind: today)::date AND d.event = \(bind: VisitEvent.opened.rawValue)), 0
        )::bigint AS "todayOpened",
        coalesce(sum(d.count) FILTER (
          WHERE d.day = \(bind: today)::date AND d.event = \(bind: VisitEvent.used.rawValue)), 0
        )::bigint AS "todayUsed"
      FROM portal_services s LEFT JOIN service_visit_daily d ON d.service_id = s.id
      GROUP BY s.portal_id
      ORDER BY s.portal_id
      """
    ).all(decoding: PortalServiceActivity.self)
  }

  @Sendable
  /// Every listed service, by name. Public: the names are already on the portal.
  func index(req: Request) async throws -> [PortalService.Public] {
    try await PortalService.query(on: req.db).sort(\.$name).all().map { try $0.toPublic() }
  }

  @Sendable
  /// Lists a new service. Its visits are counted from today.
  func create(req: Request) async throws -> Response {
    let input = try req.content.decode(PortalService.Write.self)
    let service = PortalService(
      portalID: try Self.requirePortalID(input.portalID),
      name: try Self.requireServiceName(input.name),
      resourceID: try await Self.requireResource(input.resourceID, on: req.db),
      isPublic: input.isPublic ?? false,
    )
    try await conflictOnConstraintFailure("'\(service.portalID)' is already listed.") {
      try await service.create(on: req.db)
    }
    return try await service.toPublic().encodeResponse(status: .created, for: req)
  }

  /// Most services one import may carry. The portal registers a few dozen.
  static let maximumImport = 500

  @Sendable
  /// Adds or updates services by portal id, all or none.
  ///
  /// For listing the portal's services in one go, from its `registerService` calls. A listed
  /// service keeps its resource link, which the list does not carry; its name and visibility are
  /// replaced. New services are counted from today, like one added by hand.
  func importMany(req: Request) async throws -> PortalServiceImport {
    let inputs = try req.content.decode([PortalService.ImportEntry].self)
    guard inputs.count <= Self.maximumImport else {
      throw Abort(.badRequest, reason: "Import at most \(Self.maximumImport) services at a time.")
    }
    // A repeated id is refused rather than letting the later entry win: the list showed both
    // names, and a count that disagrees with what was pasted hides which one was dropped.
    var firstEntry: [String: Int] = [:]
    var entries: [(portalID: String, name: String, isPublic: Bool)] = []
    for (index, input) in inputs.enumerated() {
      let portalID: String
      let name: String
      do {
        portalID = try Self.requirePortalID(input.portalID)
      } catch {
        throw Abort(
          .badRequest,
          reason: "Entry \(index + 1): 'portalID' must be 1–64 lowercase letters, digits and "
            + "single hyphens.")
      }
      do {
        name = try Self.requireServiceName(input.name)
      } catch let error as Abort {
        throw Abort(.badRequest, reason: "Entry \(index + 1): \(error.reason)")
      }
      if let first = firstEntry[portalID] {
        throw Abort(
          .badRequest, reason: "Entry \(index + 1): '\(portalID)' is also entry \(first).")
      }
      firstEntry[portalID] = index + 1
      entries.append((portalID, name, input.isPublic ?? false))
    }
    // One fixed order, so two imports at once lock shared rows in the same order and cannot
    // deadlock each other.
    entries.sort { $0.portalID < $1.portalID }
    let ordered = entries
    try await req.db.transaction { db in
      guard let sql = db as? any SQLDatabase else {
        throw Abort(.internalServerError, reason: "Visits need an SQL database.")
      }
      for entry in ordered {
        try await sql.raw(
          """
          INSERT INTO portal_services (id, portal_id, name, is_public, created_at, updated_at)
          VALUES (\(bind: UUID()), \(bind: entry.portalID), \(bind: entry.name),
            \(bind: entry.isPublic), now(), now())
          ON CONFLICT (portal_id) DO UPDATE
          SET name = excluded.name, is_public = excluded.is_public, updated_at = now()
          """
        ).run()
      }
    }
    return PortalServiceImport(imported: ordered.count)
  }

  @Sendable
  /// Replaces a service's name, resource link and visibility. Its portal id never changes.
  func update(req: Request) async throws -> PortalService.Public {
    let service = try await Self.find(req)
    let input = try req.content.decode(PortalService.Write.self)
    service.name = try Self.requireServiceName(input.name)
    service.$resource.id = try await Self.requireResource(input.resourceID, on: req.db)
    service.isPublic = input.isPublic ?? false
    try await service.save(on: req.db)
    return try service.toPublic()
  }

  @Sendable
  /// Removes a service nobody has visited yet. One with visits answers 409, so a typo can be
  /// undone while history is never thrown away by accident.
  func delete(req: Request) async throws -> HTTPStatus {
    let service = try await Self.find(req)
    try await conflictOnConstraintFailure("This service has visits, so it cannot be removed.") {
      try await service.delete(on: req.db)
    }
    return .noContent
  }

  private static func find(_ req: Request) async throws -> PortalService {
    guard let service = try await PortalService.find(req.parameters.get("serviceID"), on: req.db)
    else { throw Abort(.notFound) }
    return service
  }

  /// Checks a resource link points at a resource that exists, when one is given.
  private static func requireResource(_ id: UUID?, on db: any Database) async throws -> UUID? {
    guard let id else { return nil }
    guard try await Resource.find(id, on: db) != nil else {
      throw Abort(.badRequest, reason: "Resource with ID: \(id), not found.")
    }
    return id
  }
}

extension Application {
  private struct VisitOriginsKey: StorageKey {
    typealias Value = [String]
  }

  private struct VisitKeyPrefixKey: StorageKey {
    typealias Value = String
  }

  /// Browser origins the visits beacon accepts, from `VISIT_ORIGINS`. The server's own origin is
  /// always accepted as well.
  var visitOrigins: [String] {
    get { storage[VisitOriginsKey.self] ?? [] }
    set { storage[VisitOriginsKey.self] = newValue }
  }

  /// Prefix of the Valkey keys behind visit deduplication. Replaceable so each test gets a
  /// namespace of its own in the Valkey it shares with local development.
  var visitKeyPrefix: String {
    get { storage[VisitKeyPrefixKey.self] ?? "insights:visits" }
    set { storage[VisitKeyPrefixKey.self] = newValue }
  }
}
