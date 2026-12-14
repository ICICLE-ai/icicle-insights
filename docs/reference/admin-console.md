# Admin console reference

Every page, form and row action in the admin console at `/admin`, for administrators. Each page
lists what it shows and what each control changes.

## Sign-in and layout

| Part | Contents |
|---|---|
| Sign-in screen | Shown until a token proves its holder is an administrator. A **Tapis token** box, **Sign in**, and **Clear token** once a token is held |
| Refusal messages | *This token did not verify…* for an expired or foreign token. *…is signed in but is not an administrator of this deployment* for a valid non-admin |
| Sidebar | **Operations**, **Accounts**, **Resources**, **Releases**, **Metrics**, **Vaults**, **Service tokens**, **Portal services**, **Organizations**, **Administrators**, **Changes** |
| Sidebar footer | Your username, **Token expires in …**, **Sign out** |
| **← Public dashboard** | Returns to the public screens |

The token is held in memory only. Reloading the page forgets it unless TapisUI supplies it again.

## Search, sort and filter

Every table in the console has the same controls above it. They work on the rows already loaded.

| Control | Effect |
|---|---|
| Search box | Shows rows that contain every word typed, in any column the placeholder names |
| Filter dropdowns | Narrow to one value, such as a platform or a type. Each page's dropdowns are listed below |
| Column headers | Click to sort by that column; click again to reverse. Text sorts A to Z first, and counts and past dates largest or newest first. Due and expiry dates sort soonest first. Empty values always sort last |
| **Clear** | Empties the search and every dropdown. Shown only while one is set |
| Row count | *N rows*, or *N of M* while a search or filter hides rows |

| Page | Dropdowns | Sorted by default |
|---|---|---|
| Accounts | **Platform**, **Credential** | Account |
| Resources | **Platform**, **Kind**, **Status** (Failing, Collecting, Not collected yet, Tracked only) | Resource |
| Releases | **Resource** | Released, newest first |
| Metrics | None beyond the resource and metric pickers, which ask the server | Recorded, newest first |
| Vaults | **Platform**, **Expiry** | Expires, soonest first |
| Service tokens | **Status**, **Service** | Active tokens first, each group by expiry, soonest first |
| Portal services | **Signed-out visits**, **Activity** | Name |
| Organizations | **Type** in the main table. The *Waiting to be named* table has search only | Name; unnamed domains by Visits |
| Administrators | None | Username |
| Changes | **Who**, **Area**, **Result** | When, newest first |

## Operations

*Queue health, recent failures and collection progress.* **Refresh** reloads every card.

| Card | Shows |
|---|---|
| **Waiting on "metrics"** | Jobs queued and not yet picked up |
| **In progress** | Jobs a worker is running now |
| **Scheduler** | **Healthy**, *Stale — no recent heartbeat* after 2 hours of silence, or *Not seen yet*. Plus **Last seen** |
| **Credentials expiring** | Platform tokens and each service's newest token that have expired or will within 14 days, soonest first, each with **Replace**. *Nothing expires in the next two weeks.* when none |
| **Recent failures** | Collections and backups that used up their retries, newest first. *No failures recorded.* when empty |
| **Watermarks** | Per resource and metric: the last day folded into the all-time total (**Counted through**) |

## Accounts

*One per organisation or user on each platform.* Columns: **Account**, **Platform**, **Resources**,
**Credential** (*Stored in vault* or —), **Added**.

| Control | Fields or effect |
|---|---|
| **Add account** | **Platform**: GitHub, Hugging Face, Patra, GHCR, npm, PyPI. **Name**: exactly as the platform spells it |
| **Delete account** | Blocked with *Delete its N resources first* or *Delete its vault credential first*. Collected history stays in the database |

## Resources

*N resources under collection.* Search matches name, kind or account. Columns: **Resource**,
**Kind**, **Account**, **Cadence**, **Last collection**, **Next collection** (*in N days*, *Not scheduled*, or — for npm and PyPI).
**Last collection** reads *OK 3 days ago*, *Failing since yesterday*, dated from the first failure after the last success (links to **Operations**, the newest cause on hover),
*Not collected yet*, or *Not collected* for npm and PyPI.

| Control | Fields or effect |
|---|---|
| **Add resource** | **Account**, **Name** (as in its URL, stored lowercase), **Kind**, **Collect every (days)**. Collected right away, then on the cadence. Disabled until an account exists |
| **Collect now** | Queues one collection at once and shows *Collection queued for …*. **Next collection** moves one cadence ahead. Blocked with *npm is not collected*, *PyPI is not collected*, or *Its account has been deleted* on a row whose **Account** reads *Unknown* |
| **Edit** | **Name**, **Kind**, **Collect every (days)**. Moving to another account means deleting and re-adding |
| **Delete resource** | Collection stops and it leaves the dashboard. History stays in the database |

Kinds: agent, container, dataset, model, package, repository, service. The cadence limit shows
under the field, for example *1 to 7 days on github*.

## Releases

*N releases recorded.* Search matches resource or version. Columns: **Resource**, **Version**,
**Released** (month and year).

| Control | Fields or effect |
|---|---|
| **Add release** | **Resource**, **Version**, **Month**, **Year** (defaults to this month) |
| **Edit** | The same fields |
| **Delete release** | Removed from the catalog and the release charts |

## Metrics

*The 100 newest readings. Manual changes also adjust the matching all-time total.* Filter by
resource and by metric (**Every metric**); a filter shows up to 500 matches, and **Clear filters**
resets both. Columns:
**Resource**, **Metric**, **Reading**, **Recorded**.

| Control | Fields or effect |
|---|---|
| **Record reading** | **Resource**, **Metric**, **Reading** (0 or more). Also added to the all-time total |
| **Correct reading** | **Reading**. The all-time total moves by the difference. Blocked on lifetime rows: *All-time totals are derived by the server* |
| **Delete reading** | Taken back out of its all-time total. On a lifetime row, resets the total instead |

## Vaults

*One platform token per account, stored in Tapis Vault.* Columns: **Account**, **Secret name**,
**Expires**. Secret names follow `insights-{platform}-{account}`.

| Control | Fields or effect |
|---|---|
| **Add credential** | **Account** (only those without one), **Token** (hidden), **Expires on**. Never shown again |
| **Replace token** | **Token**, **Expires on** |
| **Delete credential** | Destroys every version of the secret. Collection for the account stops |

## Service tokens

*Let a deployed service post metrics for its own resource, or Tapis post the portal's daily
sign-ins.* Columns: **Label**, **Service** (*Sign-ins* for the sign-ins token), **Status**
(*Active*, *Expired* or *Revoked …*), **Expires**.

| Control | Fields or effect |
|---|---|
| **Issue token** | **Service** (a resource of kind *service*), **Deployment label**, **Lifetime in days** (1–365, default 90). The token is shown once with **Copy token**. Disabled until a service resource exists |
| **Issue sign-ins token** | **Deployment label**, **Lifetime in days**. Belongs to no resource. Tapis posts daily sign-ins to `/api/logins` with it |
| **Revoke token** | The service gets 401 on its next request. Blocked with *Already inactive* |
| **Rotate signing key** | New tokens use a new key. Existing tokens keep working until they expire |

Issuing a token for a service revokes its previous one. Issuing a sign-ins token revokes the
previous sign-ins token.

A line above the table says whether an active sign-ins token exists.

## Portal services

*The TapisUI services whose visits are counted.* Columns: **Name**, **Portal id**, **Resource**,
**Signed-out visits** (*Counted* or *Refused*), **Last visit** (*Today*, *Yesterday*, *N days ago*
or *No visits yet*), **Today** (*N opened · N used*, UTC, signed in and out), **Counted since**.

| Control | Fields or effect |
|---|---|
| **Add service** | **Portal id** (as in the portal's `registerService` call), **Name**, **Resource** (optional), **Public page**. Visits count from today |
| **Import list** | **List**: one service per line as `portal id,public or private,name`. A first line starting `portal id` is a header and skipped. Names up to 200 characters; an id may appear once. Adds new ids and renames listed ones. Resource links are kept |
| **Edit** | **Name**, **Resource**, **Public page**. The portal id cannot change |
| **Remove** | Only for a service with no visits. The portal's visits to it are refused from then on |

## Organizations

*Names and types for the email domains signed-in visitors come from.* Columns: **Name**, **Domain**,
**Type**, **Updated**.

| Control | Fields or effect |
|---|---|
| **Waiting to be named** | Shown when visits came from a domain with no name. Columns **Domain** and **Visits**. **Name it** opens **Add organization** with the domain filled in |
| **Add organization** | **Domain**, **Name**, **Type**. Past visits from the domain take the name too |
| **Import list** | **List**: one line per organization, `domain,type,name`. Adds new domains and replaces the name and type of listed ones. A bad line is named before anything is sent |
| **Edit** | **Name**, **Type**. The domain cannot change |
| **Remove** | Its visits are kept and show as the bare domain again |

## Administrators

*Tapis users who can manage the catalog, credentials and tokens.* Columns: **Username**, **Added
by**, **Since**. The root administrator is marked **Root**, and you are marked **(you)**.

| Control | Fields or effect |
|---|---|
| **Add administrator** | **Tapis username** on this deployment's tenant. Applies from their next request |
| **Remove access** | Blocked for the root administrator: *Set by ROOT_ADMIN_USERNAME* |

## Changes

*The 500 newest changes administrators made, newest first. Request contents are never kept.*
Only admin routes are listed. An administrator's own portal visits are counted as visits, not changes.
Search matches person, action or path. **Refresh** reloads.

| Column | Shows |
|---|---|
| **When** | How long ago, with the date on hover |
| **Who** | The administrator's Tapis username |
| **Action** | *Added*, *Replaced*, *Changed* or *Removed*, and the area, such as *resources* |
| **Path** | The API path, with the IDs of what changed |
| **Result** | *Done*, or *Refused (409)* for a change the server turned down |

#icicle-insights# #Reference# #Administrator#
