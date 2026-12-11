# HTTP API

Every route the server answers, who may call it, and the rules it enforces. For developers and
integrators. The live, generated reference is at `/docs`, from the document at `/openapi.json`.

## Conventions

| Topic | Rule |
|---|---|
| Base path | `/api` for everything except probes, docs and the dashboard |
| Format | JSON. Dates are ISO 8601. Days in query strings are `YYYY-MM-DD`, UTC |
| Authentication | `Authorization: Bearer <token>`: a Tapis token for administrators, or a service token |
| Unauthenticated | `401` on a route that needs a caller |
| Not permitted | `403` for a recognised caller without permission |
| Rate limit | 300 requests a minute per client address across `/api`. `429` with `Retry-After` beyond it |
| Request ID | Send `X-Request-ID` to set one; every response carries it back |

**Who** below: *Public* needs no token. *Admin* needs an administrator's Tapis token. *Admin or
service* also accepts the service token issued for that resource.

## Summaries

| Method | Path | Who | Parameters |
|---|---|---|---|
| GET | `/api/insights/summary` | Public | `from`, `to`, `platform`, `resourceID` |
| GET | `/api/insights/series` | Public | The above, plus `type` (required), `bucket` (`day` or `week`), `groupBy` (`none` or `platform`) |
| GET | `/api/insights/visits` | Public | `from`, `to`, `service` (a portal id). Daily visits per portal service, zero-filled from the day it was listed. Google, GitHub and ORCID sign-ins are left out |
| GET | `/api/insights/visits/organizations` | Public | `from`, `to`, `service`. Signed-in visits per organization, with the services behind each, and totals per type. Google, GitHub and ORCID sign-ins are left out. Days with fewer than 5 people from an organization, per service and event, are merged into one row, except for admins. Totals per type are taken after the merge |
| GET | `/api/insights/logins` | Public | `from`, `to`, `resourceID`, `groupBy` (`kind` or `source`). Sources, or kinds, under five people a day are folded into `other`. Google, GitHub and ORCID sign-ins are left out |
| GET | `/api/insights/resources` | Public | The above range filters, plus `sort` (metric id, default `stars`), `order` (`desc` or `asc`), `limit` (1–500, default 50), `offset`, `kind` |

`to` defaults to today, and a later day counts as today. `from` defaults to 90 days before `to`. A
range may span at most 731 days.

## Catalog

| Method | Path | Who | Notes |
|---|---|---|---|
| GET | `/api/accounts` | Public | |
| POST | `/api/accounts` | Admin | `name`, `platform`. Name stored lowercase; unique per platform |
| GET | `/api/accounts/{id}` | Public | |
| PATCH | `/api/accounts/{id}` | Admin | `followers` |
| DELETE | `/api/accounts/{id}` | Admin | `409` while it has resources or a credential |
| GET | `/api/resources` | Public | Includes Patra card details, cross-registry `links`, and `lastCollectedAt` |
| POST | `/api/resources` | Admin | `name`, `type`, `accountID`, optional `collectionIntervalDays`. Collected at once |
| GET | `/api/resources/{id}` | Public | |
| PATCH | `/api/resources/{id}` | Admin | `name`, `type`, `collectionIntervalDays` |
| DELETE | `/api/resources/{id}` | Admin | Soft delete; history is kept |
| POST | `/api/resources/{id}/collect` | Admin | Queues a collection now and books the next one a cadence ahead. `202` with the resource. `409` for npm, PyPI or a deleted account. `503` if the queue refuses the job |
| GET | `/api/releases` | Public | |
| POST | `/api/releases` | Admin | `resourceID`, `version`, `month`, `year` (1970–2100) |
| GET | `/api/releases/{id}` | Public | |
| PATCH | `/api/releases/{id}` | Admin | `version`, and `month` with `year` together |
| DELETE | `/api/releases/{id}` | Admin | |

## Metrics

| Method | Path | Who | Notes |
|---|---|---|---|
| GET | `/api/metrics` | Public | `resourceID`, `type`, `limit` (1–1000, default 1000). The newest readings, returned oldest first |
| POST | `/api/metrics` | Admin | `resourceID`, `type`, `reading` (0 or more). Not a lifetime type |
| POST | `/api/resources/{id}/metrics` | Admin or service | `type`, `reading`. 60 requests a minute per service token |
| POST | `/api/resources/{id}/logins` | Admin or service | `day`, `sources` (`kind`, `name`, `logins`, `uniqueUsers`). Only the resource in `LOGIN_RESOURCE_ID`, else `403`. Replaces the day. Body up to 1 MB. 60 requests a minute per service token. `200`, or `400` naming the broken rule, `409` when two posts for one day race. A second post for a day waits for the first, then replaces it |
| GET | `/api/metrics/{id}` | Public | |
| PATCH | `/api/metrics/{id}` | Admin | `reading`, `type` |
| DELETE | `/api/metrics/{id}` | Admin | |

A recorded, corrected or deleted reading of a windowed type also moves its lifetime total.

## Administration

| Method | Path | Who | Notes |
|---|---|---|---|
| GET | `/api/vaults` | Admin | Names and expiry dates; never secret values |
| POST | `/api/vaults` | Admin | `accountID`, `token`, `expires` (`day`, `month`, `year`). Writes the secret to Tapis Vault |
| GET | `/api/vaults/{id}` | Admin | |
| PATCH | `/api/vaults/{id}` | Admin | `token`, `expires` |
| DELETE | `/api/vaults/{id}` | Admin | Also destroys the secret in Tapis Vault |
| GET | `/api/admins` | Admin | The console uses it to check a sign-in |
| POST | `/api/admins` | Admin | `username`. `409` if already an administrator |
| DELETE | `/api/admins/{id}` | Admin | `403` for the root administrator |
| GET | `/api/service-tokens` | Admin | Every token issued, without values |
| POST | `/api/service-tokens` | Admin | `resourceID`, `label`, `expiresInDays` (1–365, default 90). Returns the token once |
| POST | `/api/service-tokens/{id}/revoke` | Admin | |
| POST | `/api/service-tokens/rotate-key` | Admin | Returns the new `activeKid` |
| GET | `/api/admin/queues` | Admin | Queue depth and scheduler heartbeat |
| GET | `/api/admin/failures` | Admin | `limit` (1–200, default 50) |
| DELETE | `/api/admin/failures/:failureID` | Admin | Permanently dismiss one failure |
| DELETE | `/api/admin/failures` | Admin | Permanently clear all recorded failures |
| GET | `/api/admin/watermarks` | Admin | |
| GET | `/api/admin/logins` | Admin | `resourceID`: the resource in `LOGIN_RESOURCE_ID`, or null |
| GET | `/api/admin/audit` | Admin | `limit` (1–500, default 100). Administrators' writes, newest first: who, method, route, path and status. Never request bodies |

## Outside `/api`

| Method | Path | Answers |
|---|---|---|
| GET | `/health` | `{"status":"ok"}` while the process runs |
| GET | `/ready` | `{"status":"ready"}` when PostgreSQL and Valkey both answer, otherwise `503` |
| GET | `/openapi.json` | The OpenAPI document |
| GET | `/docs` | The interactive API reference |
| GET | `/dashboard` | Permanent redirect to `/` |
| GET | anything else | The dashboard, or `404` for unknown `/api` paths and missing files |

Probes are not rate limited.

## Visits

| Method | Path | Who | Parameters |
|---|---|---|---|
| POST | `/api/visits` | Anyone, from a listed origin | `service` (a portal id), `event` (`opened` or `used`, default `opened`). Signed in with a Tapis token, or signed out on a public service. `204` whether counted or not. `400` unlisted service, `401` signed out on a private service, `403` unlisted origin. Body up to 1 KB |
| GET | `/api/portal-services` | Public | Every listed service |
| GET | `/api/portal-services/activity` | Admin | Per service: `lastVisitDay`, `todayOpened`, `todayUsed`. Every audience, sign-in providers included |
| POST | `/api/portal-services` | Admin | `portalID`, `name`, `resourceID`, `isPublic`. `409` when the portal id is listed |
| POST | `/api/portal-services/import` | Admin | An array of `portalID`, `name`, `isPublic`, up to 500. Adds each id, or replaces the name and visibility of one already listed. Resource links are kept. All or none: `400` names the first bad entry, including an id given twice |
| PUT | `/api/portal-services/{id}` | Admin | `name`, `resourceID`, `isPublic`. The portal id never changes |
| DELETE | `/api/portal-services/{id}` | Admin | `409` when the service has visits |
| GET | `/api/organizations` | Admin | Every named organization |
| GET | `/api/organizations/unclassified` | Admin | Domains with visits but no name, most visited first |
| POST | `/api/organizations` | Admin | `domain`, `name`, `type`. The domain is reduced to the form visits record. `400` for a sign-in provider such as `github.com`, `409` when already named |
| POST | `/api/organizations/import` | Admin | An array of the above, up to 2,000. Adds each domain or replaces its name and type. All or none |
| PUT | `/api/organizations/{id}` | Admin | `name`, `type`. The domain never changes |
| DELETE | `/api/organizations/{id}` | Admin | Unnames the domain. Its visits are kept |

#icicle-insights# #Reference# #Developer#
