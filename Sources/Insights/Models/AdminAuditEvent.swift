import Fluent
import Vapor

import struct Foundation.Date
import struct Foundation.UUID

/// One change an administrator made through the API: who, which route, and how it ended.
///
/// Several people manage the catalog, credentials and tokens across ten console pages. Without
/// this, a deleted resource or a revoked token had no answer to "who did that, and when".
///
/// Request bodies are never kept. A body can hold a platform token or a vault secret, and the
/// route and path say what was changed without them.
final class AdminAuditEvent: Model, @unchecked Sendable {
  static let schema = "admin_audit_events"

  @ID(key: .id)
  var id: UUID?

  /// The administrator's Tapis username.
  @Field(key: "actor")
  var actor: String

  @Field(key: "method")
  var method: String

  /// The route as declared, such as `/api/resources/:resourceID`, so changes group by action.
  @Field(key: "route")
  var route: String

  /// The path as requested, with the IDs that say which record changed. Never the query string.
  @Field(key: "path")
  var path: String

  /// The response status: a refused or failed change is recorded too.
  @Field(key: "status")
  var status: Int

  @Timestamp(key: "created_at", on: .create)
  var createdAt: Date?

  init() {}

  init(actor: String, method: String, route: String, path: String, status: Int) {
    self.actor = actor
    self.method = method
    self.route = route
    self.path = path
    self.status = status
  }

  /// The shape `GET /api/admin/audit` returns.
  struct Public: Content {
    var id: UUID?
    var actor: String
    var method: String
    var route: String
    var path: String
    var status: Int
    var createdAt: Date?
  }

  func toPublic() -> Public {
    Public(
      id: id, actor: actor, method: method, route: route, path: path, status: status,
      createdAt: createdAt)
  }
}
