import Fluent
import Vapor

import struct Foundation.Date
import struct Foundation.UUID

extension Organization {
  /// A named organization as the API returns it.
  struct Public: Content {
    var id: UUID
    var domain: String
    var name: String
    var type: OrganizationType
    var updatedAt: Date?
  }

  /// `POST /api/organizations`, each entry of `POST /api/organizations/import`, and
  /// `PUT /api/organizations/{id}`.
  ///
  /// The domain is reduced to the form visits record, so `cse.osu.edu` is stored as `osu.edu`.
  /// It is fixed after creation and ignored on update.
  struct Write: Content {
    var domain: String
    var name: String
    var type: OrganizationType
  }

  func toPublic() throws -> Public {
    Public(id: try requireID(), domain: domain, name: name, type: type, updatedAt: updatedAt)
  }
}

/// `POST /api/organizations/import`: how many domains were added or replaced.
struct OrganizationImport: Content {
  var imported: Int
}

/// `GET /api/organizations/unclassified`: a domain visits came from that has no name yet.
struct UnclassifiedDomain: Content {
  var domain: String
  /// Signed-in visits from it, opens and uses together, all time.
  var visits: Int
}

/// `GET /api/insights/visits/organizations`: signed-in visits per organization over a range.
struct VisitOrganizationBreakdown: Content {
  /// `YYYY-MM-DD`, the first day of the range.
  var from: String
  /// `YYYY-MM-DD`, the last day of the range, inclusive.
  var to: String
  /// The portal id the counts are limited to, when one was asked for.
  var service: String?
  /// True when small organizations were merged into one row, as they are for everyone but
  /// administrators.
  var grouped: Bool
  /// When grouped, the fewest people from one organization on one day, for one service and event,
  /// whose visits are counted under its own name.
  var minimumPublicCount: Int
  /// Most opened first; the merged row, if any, last.
  var organizations: [VisitOrganizationCount]
  /// Totals per kind, counted before any merging.
  var kinds: [VisitKindCount]
}

/// One organization's signed-in visits within a ``VisitOrganizationBreakdown``.
struct VisitOrganizationCount: Content {
  /// The domain, or `tacc`, `unknown`, or `other` for the merged row.
  var key: String
  /// The administrator's name for it, else the domain itself.
  var name: String
  /// An ``OrganizationType``, or `unclassified` or `grouped`.
  var kind: String
  /// Signed-in user-days that opened a service.
  var opened: Int
  /// Signed-in user-days that used a service.
  var used: Int
  /// The services behind the totals, most opened first.
  var services: [VisitOrganizationService]
}

/// One service's share of an organization's visits.
struct VisitOrganizationService: Content {
  var portalID: String
  var name: String
  var opened: Int
  var used: Int
}

/// Visits summed over every organization of one kind.
struct VisitKindCount: Content {
  var kind: String
  var opened: Int
  var used: Int
}
