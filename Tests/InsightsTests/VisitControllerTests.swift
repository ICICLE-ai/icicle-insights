import Fluent
import Foundation
import Testing
import VaporTesting

@testable import Insights

@Suite("Visit Controller", .serialized)
struct VisitControllerTests {
  private let portal = "https://icicleai.tapis.io"

  /// The app with the portal listed as a visit origin.
  private func withVisitsApp(_ test: (Application) async throws -> Void) async throws {
    try await withInsightsApp(setUp: { $0.visitOrigins = [portal] }, test)
  }

  @discardableResult
  private func listService(
    _ portalID: String, isPublic: Bool = false, on app: Application
  ) async throws -> PortalService {
    let service = PortalService(portalID: portalID, name: portalID, isPublic: isPublic)
    try await service.create(on: app.db)
    return service
  }

  private func visit(
    _ service: String, event: VisitEvent = .opened, token: String? = nil,
    origin: String? = "https://icicleai.tapis.io", address: String = "203.0.113.7",
    on app: Application, expect status: HTTPStatus = .noContent,
  ) async throws {
    var headers: HTTPHeaders = ["X-Forwarded-For": address]
    if let origin { headers.add(name: .origin, value: origin) }
    if let token { headers.add(name: .authorization, value: "Bearer \(token)") }
    try await app.testing().test(
      .POST, "api/visits", headers: headers,
      beforeRequest: { req in try req.content.encode(VisitReport(service: service, event: event)) },
      afterResponse: { res async throws in #expect(res.status == status) },
    )
  }

  private func counts(on app: Application) async throws -> [String: Int] {
    var result: [String: Int] = [:]
    for row in try await ServiceVisitDaily.query(on: app.db).all() {
      result["\(row.event.rawValue)/\(row.audience.rawValue)", default: 0] += row.count
    }
    return result
  }

  // MARK: - Beacon

  @Test
  func `A signed-in user is counted once per service and day`() async throws {
    try await withVisitsApp { app in
      try await listService("smart-labeler", on: app)
      let ada = try await signTapisToken(on: app, username: "ada")
      let grace = try await signTapisToken(on: app, username: "grace")

      try await visit("smart-labeler", token: ada, on: app)
      try await visit("smart-labeler", token: ada, on: app)
      try await visit("smart-labeler", token: ada, address: "198.51.100.1", on: app)
      try await visit("smart-labeler", token: grace, on: app)
      try await visit("smart-labeler", event: .used, token: ada, on: app)

      #expect(try await counts(on: app) == ["opened/signed_in": 2, "used/signed_in": 1])
    }
  }

  @Test
  func `Signed out, only a public service counts, once per address`() async throws {
    try await withVisitsApp { app in
      try await listService("insights", isPublic: true, on: app)
      try await listService("smart-labeler", on: app)

      try await visit("insights", on: app)
      try await visit("insights", on: app)
      try await visit("insights", address: "198.51.100.1", on: app)
      try await visit("smart-labeler", on: app, expect: .unauthorized)

      #expect(try await counts(on: app) == ["opened/anonymous": 2])
    }
  }

  @Test
  func `A forged token is never counted as signed in`() async throws {
    try await withVisitsApp { app in
      try await listService("smart-labeler", on: app)
      let forged = try await signTapisToken(on: app, username: "ada", key: TestKeys.foreignPEM)

      try await visit("smart-labeler", token: forged, on: app, expect: .unauthorized)
      #expect(try await counts(on: app).isEmpty)
    }
  }

  @Test
  func `Another website or a missing origin is refused`() async throws {
    try await withVisitsApp { app in
      try await listService("insights", isPublic: true, on: app)

      try await visit("insights", origin: "https://evil.example", on: app, expect: .forbidden)
      try await visit("insights", origin: nil, on: app, expect: .forbidden)
      #expect(try await counts(on: app).isEmpty)
    }
  }

  @Test(arguments: ["unlisted", "Smart-Labeler", "smart--labeler", "<script>", ""])
  func `Unlisted or malformed services are refused`(service: String) async throws {
    try await withVisitsApp { app in
      try await listService("smart-labeler", isPublic: true, on: app)
      try await visit(service, on: app, expect: .badRequest)
      #expect(try await counts(on: app).isEmpty)
    }
  }

  @Test
  func `The dashboard's own origin is accepted without listing it`() async throws {
    try await withInsightsApp { app in
      try await listService("insights", isPublic: true, on: app)
      try await app.testing().test(
        .POST, "api/visits",
        headers: [
          "Origin": "https://insights.pods.icicleai.tapis.io",
          "Host": "insights.pods.icicleai.tapis.io",
          "X-Forwarded-For": "203.0.113.7",
        ],
        beforeRequest: { req in try req.content.encode(VisitReport(service: "insights")) },
        afterResponse: { res async throws in #expect(res.status == .noContent) },
      )
    }
  }

  // MARK: - Read and list

  @Test
  func `The series zero-fills from the day a service was listed`() async throws {
    try await withVisitsApp { app in
      try await listService("smart-labeler", on: app)
      let ada = try await signTapisToken(on: app, username: "ada")
      try await visit("smart-labeler", token: ada, on: app)

      let today = UTCDay.string(from: Date())
      try await app.testing().test(
        .GET, "api/insights/visits",
        afterResponse: { res async throws in
          #expect(res.status == .ok)
          let series = try res.content.decode(VisitSeries.self)
          let service = try #require(series.services.first)
          // Listed today, so today is its only known day.
          #expect(service.points.map(\.t) == [today])
          #expect(service.totals.openedSignedIn == 1)
        },
      )
    }
  }

  @Test
  func `Only admins edit the list, and a visited service cannot be removed`() async throws {
    try await withVisitsApp { app in
      let write = PortalService.Write(portalID: "feast", name: "FEAST", isPublic: false)
      try await app.testing().test(
        .POST, "api/portal-services", headers: app.userAuth,
        beforeRequest: { req in try req.content.encode(write) },
        afterResponse: { res async throws in #expect(res.status == .forbidden) },
      )

      var created: PortalService.Public?
      try await app.testing().test(
        .POST, "api/portal-services", headers: app.adminAuth,
        beforeRequest: { req in try req.content.encode(write) },
        afterResponse: { res async throws in
          #expect(res.status == .created)
          created = try res.content.decode(PortalService.Public.self)
        },
      )
      let id = try #require(created?.id)

      let ada = try await signTapisToken(on: app, username: "ada")
      try await visit("feast", token: ada, on: app)

      try await app.testing().test(
        .DELETE, "api/portal-services/\(id)", headers: app.adminAuth,
        afterResponse: { res async throws in #expect(res.status == .conflict) },
      )
    }
  }
}
