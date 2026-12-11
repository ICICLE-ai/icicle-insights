import Fluent
import Vapor

/// Registers the application's public HTTP, dashboard, and OpenAPI routes.
///
/// - Parameter app: The configured Vapor application whose router receives the endpoints.
/// - Throws: Any error raised while a route collection or OpenAPI document is registered.
func routes(_ app: Application) throws {
  // Both authenticators run on every `/api` request and neither rejects anything: each logs in
  // its own identity if the bearer value is one it recognizes, and returns quietly otherwise.
  // That is what keeps reads open to anonymous callers while `Require` — attached per route
  // inside each controller — decides who may write.
  // Per-IP ceiling ahead of the authenticators: it is the only identity available before
  // anything has been verified, and it is what stops an unauthenticated flood.
  let api =
    app
    .grouped("api")
    .grouped(RateLimiter.perAddress)
    .grouped(TapisAuthenticator(), ServiceTokenAuthenticator())
    // After the authenticators, so it knows who is acting. It records admin writes only.
    .grouped(AdminAuditMiddleware())

  try api.register(collection: AccountController())
  try api.register(collection: VaultController())
  try api.register(collection: ResourceController())
  try api.register(collection: ReleaseController())
  try api.register(collection: MetricController())
  try api.register(collection: ServiceTokenController())
  try api.register(collection: AdminController())
  try api.register(collection: AdminInsightController())
  // Public summaries totalled in SQL. Inside `api` like every other read, so the per-address
  // limit covers them: each request is heavier than a plain list, which is a reason to keep the
  // limiter in front, not to exempt them.
  try api.register(collection: InsightsController())
  // The portal's visit beacon, its read and the list of services it accepts. The beacon reads the
  // Tapis identity the authenticators above already resolved, so it must stay inside `api`.
  try api.register(collection: VisitController())
  // Visits per organization, and the administrators' names for the domains visits record.
  try api.register(collection: OrganizationController())
  // The sign-in webhook and its public read. One collection because both describe the same
  // tables; each route carries its own guard.
  try api.register(collection: LoginController())

  // Outside `api`, so orchestrator probes are neither rate limited nor made to look like API
  // traffic in the logs.
  try app.register(collection: HealthController())

  try registerOpenAPI(app)

  // Last by authorship and lowest-specificity by route shape. Concrete API, docs, and probe
  // routes win; unknown API/file paths remain real 404s rather than returning the dashboard's HTML.
  try app.register(collection: SPAController())
}
