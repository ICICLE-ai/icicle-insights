import Fluent
import Vapor

import struct Foundation.Date
import struct Foundation.UUID

/// `POST /api/visits`: one visitor opened or used one service.
struct VisitReport: Content {
  /// TapisUI's id for the service, as listed in `/api/portal-services`.
  var service: String
  /// `opened` (default) or `used`.
  var event: VisitEvent?
}

extension PortalService {
  /// A listed service as the API returns it.
  struct Public: Content {
    var id: UUID
    var portalID: String
    var name: String
    var resourceID: UUID?
    var isPublic: Bool
    var createdAt: Date?
  }

  /// `POST /api/portal-services` and `PUT /api/portal-services/{id}`.
  ///
  /// A replace, not a patch, so clearing the resource link is just leaving it out. `portalID` is
  /// fixed after creation, because the portal's code names it; it is ignored on update.
  struct Write: Content {
    var portalID: String
    var name: String
    var resourceID: UUID?
    var isPublic: Bool?
  }

  /// One entry of `POST /api/portal-services/import`.
  ///
  /// Its own type rather than ``Write`` because an import never touches the resource link. A
  /// `resourceID` the contract accepted and then ignored would mislead whoever calls it.
  struct ImportEntry: Content {
    var portalID: String
    var name: String
    var isPublic: Bool?
  }

  func toPublic() throws -> Public {
    Public(
      id: try requireID(), portalID: portalID, name: name, resourceID: $resource.id,
      isPublic: isPublic, createdAt: createdAt)
  }
}

/// `POST /api/portal-services/import`: how many services were added or updated.
struct PortalServiceImport: Content {
  var imported: Int
}

/// `GET /api/insights/visits`: daily visits per service over a range.
struct VisitSeries: Content {
  /// `YYYY-MM-DD`, the first day of the range.
  var from: String
  /// `YYYY-MM-DD`, the last day of the range, inclusive.
  var to: String
  /// Most opened by signed-in users first.
  var services: [VisitServiceSeries]
}

/// One service's visits within a ``VisitSeries``.
struct VisitServiceSeries: Content {
  var portalID: String
  var name: String
  var resourceID: UUID?
  var isPublic: Bool
  /// Sums over the range, one per event and audience.
  var totals: VisitCounts
  /// One point per day from the later of `from` and the day the service was listed. Counting
  /// happens on the server, so a day with no point before that is unknown and every day after is
  /// real, zero included.
  var points: [VisitPoint]
}

/// Counts for each event and audience.
struct VisitCounts: Content, Equatable {
  /// Distinct signed-in users who opened the service.
  var openedSignedIn: Int
  /// Distinct signed-in users who used it.
  var usedSignedIn: Int
  /// Distinct network addresses that opened a public service while signed out. Not verified.
  var openedAnonymous: Int
  /// Distinct network addresses that used a public service while signed out. Not verified.
  var usedAnonymous: Int

  static let zero = VisitCounts(
    openedSignedIn: 0, usedSignedIn: 0, openedAnonymous: 0, usedAnonymous: 0)
}

/// One day of a ``VisitServiceSeries``.
struct VisitPoint: Content, Equatable {
  /// `YYYY-MM-DD`, UTC.
  var t: String
  var counts: VisitCounts
}

/// `GET /api/portal-services/activity`: whether visits are reaching one service.
struct PortalServiceActivity: Content {
  var portalID: String
  /// The latest UTC day with any visit, `YYYY-MM-DD`, or nil when none has arrived yet.
  var lastVisitDay: String?
  /// Opens today, UTC, across every audience.
  var todayOpened: Int
  /// Uses today, UTC, across every audience.
  var todayUsed: Int
}
