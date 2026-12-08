import Fluent
import Foundation
import Redis
import Testing
import Vapor
import VaporTesting

@testable import Insights

@Suite("Admin insight controller", .serialized)
struct AdminInsightControllerTests {
  @Test
  func `Watermarks are projected with resource context for admins only`() async throws {
    try await withInsightsApp { app in
      let account = try await makeAccount(on: app.db)
      let resource = try await makeResource(on: app.db, accountID: try account.requireID())
      let countedThrough = Date().addingTimeInterval(-86_400)
      let watermark = MetricWatermark(
        resourceID: try resource.requireID(),
        type: .views,
        countedThrough: countedThrough
      )
      try await watermark.create(on: app.db)

      try await app.testing().test(
        .GET,
        "api/admin/watermarks",
        headers: app.adminAuth,
        afterResponse: { response async throws in
          #expect(response.status == .ok)
          let rows = try response.content.decode([WatermarkInsight].self)
          let row = try #require(rows.first)
          #expect(row.resourceID == resource.id)
          #expect(row.resourceName == resource.name)
          #expect(row.type == .views)
          #expect(abs(row.countedThrough.timeIntervalSince(countedThrough)) < 1)
        }
      )

      try await app.testing().test(
        .GET,
        "api/admin/watermarks",
        headers: app.userAuth,
        afterResponse: { response async throws in
          #expect(response.status == .forbidden)
        }
      )
    }
  }

  @Test
  func `Queue insight reports depth and a fresh scheduler heartbeat`() async throws {
    try await withInsightsApp { app in
      let heartbeat = Date()
      try await app.redis
        .set(
          RedisKey(SchedulerHeartbeat.redisKey),
          to: String(heartbeat.timeIntervalSince1970)
        )
        .get()

      try await app.testing().test(
        .GET,
        "api/admin/queues",
        headers: app.adminAuth,
        afterResponse: { response async throws in
          #expect(response.status == .ok)
          let insight = try response.content.decode(QueueInsight.self)
          #expect(insight.queue == "metrics")
          #expect(insight.pending >= 0)
          #expect(insight.processing >= 0)
          #expect(insight.schedulerState == "healthy")
          #expect(insight.schedulerLastSeenAt != nil)
        }
      )

      _ = try await app.redis.delete(RedisKey(SchedulerHeartbeat.redisKey)).get()
    }
  }

  @Test
  func `Queue insight remains readable when Redis is unavailable`() async throws {
    try await withInsightsApp(
      setUp: { app in
        app.redis.configuration = try RedisConfiguration(hostname: "127.0.0.1", port: 6399)
      },
      { app in
        try await app.testing().test(
          .GET,
          "api/admin/queues",
          headers: app.adminAuth,
          afterResponse: { response async throws in
            #expect(response.status == .ok)
            let insight = try response.content.decode(QueueInsight.self)
            #expect(insight.schedulerState == "unavailable")
            #expect(insight.pending == 0)
            #expect(insight.processing == 0)
          }
        )
      }
    )
  }

  @Test
  func `Recent failures are newest first and bounded by limit`() async throws {
    try await withInsightsApp { app in
      let account = try await makeAccount(on: app.db)
      let accountID = try account.requireID()
      let older = JobFailure(
        accountID: accountID,
        job: "SyncGitHubOrgStats",
        subject: account.name,
        identifier: "older",
        details: "Older failure",
        severity: "warning",
        failedAt: Date().addingTimeInterval(-120)
      )
      let newest = JobFailure(
        accountID: accountID,
        job: "SyncGitHubOrgStats",
        subject: account.name,
        identifier: "newest",
        details: "Newest failure",
        severity: "critical"
      )
      try await older.create(on: app.db)
      try await newest.create(on: app.db)

      try await app.testing().test(
        .GET,
        "api/admin/failures?limit=1",
        headers: app.adminAuth,
        afterResponse: { response async throws in
          #expect(response.status == .ok)
          let rows = try response.content.decode([JobFailureInsight].self)
          #expect(rows.count == 1)
          #expect(rows.first?.identifier == "newest")
          #expect(rows.first?.accountID == accountID)
        }
      )
    }
  }

  @Test
  func `Admins can dismiss one failure without removing other failures`() async throws {
    try await withInsightsApp { app in
      let failure = JobFailure(
        job: "BackupDatabase", subject: "Database", identifier: "backup_failed",
        details: "Upload failed", severity: "warning"
      )
      let other = JobFailure(
        job: "BackupDatabase", subject: "Database", identifier: "backup_failed",
        details: "Another failure", severity: "warning"
      )
      try await failure.create(on: app.db)
      try await other.create(on: app.db)
      let path = "api/admin/failures/\(try failure.requireID())"

      try await app.testing().test(
        .DELETE, path, headers: app.adminAuth,
        afterResponse: { response async throws in
          #expect(response.status == .noContent)
        }
      )
      #expect(try await JobFailure.find(failure.id, on: app.db) == nil)
      #expect(try await JobFailure.find(other.id, on: app.db) != nil)
      try await app.testing().test(
        .DELETE, path, headers: app.adminAuth,
        afterResponse: { response async throws in
          #expect(response.status == .notFound)
        }
      )
    }
  }

  @Test
  func `Clearing failures is admin only and removes entries beyond the display limit`() async throws
  {
    try await withInsightsApp { app in
      for index in 0..<51 {
        try await JobFailure(
          job: "BackupDatabase", subject: "Database", identifier: "backup_failed",
          details: "Failure \(index)", severity: "warning"
        ).create(on: app.db)
      }
      let failure = try #require(try await JobFailure.query(on: app.db).first())
      for path in ["api/admin/failures", "api/admin/failures/\(try failure.requireID())"] {
        try await app.testing().test(
          .DELETE, path, headers: app.userAuth,
          afterResponse: { response async throws in
            #expect(response.status == .forbidden)
          }
        )
        try await app.testing().test(
          .DELETE, path,
          afterResponse: { response async throws in
            #expect(response.status == .unauthorized)
          }
        )
      }
      #expect(try await JobFailure.query(on: app.db).count() == 51)
      for _ in 0..<2 {
        try await app.testing().test(
          .DELETE, "api/admin/failures", headers: app.adminAuth,
          afterResponse: { response async throws in
            #expect(response.status == .noContent)
          }
        )
        #expect(try await JobFailure.query(on: app.db).count() == 0)
      }
    }
  }

  @Test
  func `Admin writes are recorded without their bodies, and reads are not`() async throws {
    try await withInsightsApp { app in
      try await app.testing().test(
        .POST, "api/accounts", headers: app.adminAuth,
        beforeRequest: { req in
          try req.content.encode(Account.Create(name: "icicle-ai", platform: .github))
        },
      )
      // Refused changes count too: the record answers "who tried".
      try await app.testing().test(
        .POST, "api/accounts", headers: app.adminAuth,
        beforeRequest: { req in try req.content.encode(["name": "missing-platform"]) },
      )
      // Not an admin, or only reading: nothing to record.
      try await app.testing().test(
        .POST, "api/accounts", headers: app.userAuth,
        beforeRequest: { req in
          try req.content.encode(Account.Create(name: "intruder", platform: .github))
        },
      )
      try await app.testing().test(.GET, "api/accounts", headers: app.adminAuth)

      try await app.testing().test(
        .GET, "api/admin/audit", headers: app.adminAuth,
        afterResponse: { res async throws in
          #expect(res.status == .ok)
          let events = try res.content.decode([AdminAuditEvent.Public].self)
          #expect(events.count == 2)
          #expect(events.allSatisfy { $0.actor == app.rootAdmin && $0.route == "/api/accounts" })
          #expect(events.contains { (200..<300).contains($0.status) })
          #expect(events.contains { (400..<500).contains($0.status) })
        },
      )
      try await app.testing().test(
        .GET, "api/admin/audit", headers: app.userAuth,
        afterResponse: { res async throws in #expect(res.status == .forbidden) },
      )
    }
  }
}
