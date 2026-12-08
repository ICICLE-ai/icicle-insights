import Fluent
import Vapor

/// Records every change an administrator makes: a write by a signed-in admin, after it answers.
///
/// Placed after the authenticators so the identity is known, and on the whole `/api` group so a
/// new admin route is covered without anyone remembering to add it. Reads are skipped; they
/// change nothing and would bury the changes.
///
/// A failure to record is logged, never raised: the change has already happened, and failing the
/// response would tell the admin it did not.
struct AdminAuditMiddleware: AsyncMiddleware {
  /// Methods that change nothing.
  static let reads: [HTTPMethod] = [.GET, .HEAD, .OPTIONS]

  func respond(to request: Request, chainingTo next: any AsyncResponder) async throws -> Response {
    let response: Response
    do {
      response = try await next.respond(to: request)
    } catch {
      // Errors become responses further out; record the status they will carry.
      let status = (error as? any AbortError)?.status ?? .internalServerError
      await record(request, status: status)
      throw error
    }
    await record(request, status: response.status)
    return response
  }

  private func record(_ request: Request, status: HTTPStatus) async {
    guard !Self.reads.contains(request.method),
      let user = request.auth.get(TapisUser.self), user.isAdmin
    else { return }

    let route =
      request.route.map { "/" + $0.path.map(\.description).joined(separator: "/") }
      ?? request.url.path
    let event = AdminAuditEvent(
      actor: user.username, method: request.method.rawValue, route: route,
      path: request.url.path, status: Int(status.code))
    do {
      try await event.create(on: request.db)
    } catch {
      request.logger.error(
        "Could not record an administrator's change.",
        metadata: ["error": "\(String(reflecting: error))", "route": "\(route)"])
    }
  }
}
