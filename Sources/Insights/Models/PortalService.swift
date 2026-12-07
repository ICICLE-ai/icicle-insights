import Fluent

import struct Foundation.Date
import struct Foundation.UUID

/// What a visit records: that a service was opened, or that it was really used.
///
/// `CaseIterable` makes SwiftOpenAPI emit the allowed values instead of a bare string.
enum VisitEvent: String, Codable, CaseIterable, Sendable {
  /// The portal mounted the service's page. Sent for every service by the portal's wrapper.
  case opened
  /// The service did its job, such as submitting a run. Sent only by services that opt in.
  case used
}

/// Who a visit was counted for.
enum VisitAudience: String, Codable, CaseIterable, Sendable {
  /// A verified Tapis user, counted once per service, event and day.
  case signedIn = "signed_in"
  /// No token, on a public service only, counted once per network address per day. Can be
  /// inflated by anyone with many addresses, so it is never added to the signed-in figures.
  case anonymous
}

/// An ICICLE service as the portal names it, and whether visits to it are accepted.
///
/// The list is what keeps junk out: a visit naming anything not here is refused. `portalID` is
/// TapisUI's own service id, such as `smart-labeler`, because that is what the portal knows when
/// a page opens. The link to a catalog resource is optional; several portal pages are ICICLE
/// services that Insights does not collect metrics for.
final class PortalService: Model, @unchecked Sendable {
  static let schema = "portal_services"

  @ID(key: .id)
  var id: UUID?

  /// TapisUI's service id. Lowercase letters, digits and hyphens, 1–64 characters.
  @Field(key: "portal_id")
  var portalID: String

  /// What the dashboard calls it.
  @Field(key: "name")
  var name: String

  /// The catalog resource this service is, when there is one.
  @OptionalParent(key: "resource_id")
  var resource: Resource?

  /// True when the portal shows the service to signed-out visitors, which is the only case
  /// anonymous visits are accepted for.
  @Field(key: "is_public")
  var isPublic: Bool

  @Timestamp(key: "created_at", on: .create)
  var createdAt: Date?

  @Timestamp(key: "updated_at", on: .update)
  var updatedAt: Date?

  init() {}

  init(
    id: UUID? = nil, portalID: String, name: String, resourceID: Resource.IDValue? = nil,
    isPublic: Bool = false,
  ) {
    self.id = id
    self.portalID = portalID
    self.name = name
    $resource.id = resourceID
    self.isPublic = isPublic
  }
}

/// One service's visit count for one UTC day, event, audience and organization.
///
/// Incremented in place by the visits webhook, after Valkey has confirmed the visitor was not
/// already counted today. Nothing here can name a visitor.
final class ServiceVisitDaily: Model, @unchecked Sendable {
  static let schema = "service_visit_daily"

  @ID(key: .id)
  var id: UUID?

  @Parent(key: "service_id")
  var service: PortalService

  /// The UTC calendar day, stored as a PostgreSQL `date`.
  @Field(key: "day")
  var day: Date

  @Field(key: "event")
  var event: VisitEvent

  @Field(key: "audience")
  var audience: VisitAudience

  /// The signed-in visitor's ``VisitOrganization`` key, such as `osu.edu`. Empty for anonymous
  /// visits, which have no account to take it from.
  @Field(key: "organization")
  var organization: String

  @Field(key: "count")
  var count: Int

  init() {}
}
