# Dashboard reference

Every public screen, control and URL parameter of the dashboard, for readers and for anyone linking
to a specific view. The admin console is in [Admin console reference](admin-console.md).

## Header

Present on every public screen.

| Control | What it does |
|---|---|
| **ICICLE Insights** | Returns to the overview |
| Platform picker (**All platforms**) | Limits every screen to one platform. npm and PyPI are not offered, because they are not collected. The search box also finds resources by name; choosing one opens its page. Hidden on **Usage** |
| **30d · 90d · 6m · 1y** | Sets the date range: 30, 90, 182 or 365 days ending today. Default **90d** |
| Moon or sun button | Switches between light and dark themes |
| **Admin**, or your username | Opens the admin console. Shows your username once you are signed in |

The navigation under the header links **Overview**, **Models**, **Resources**, **Releases**,
and **Usage**. An old `/provenance` link opens **Models**.

## URL parameters

Every filter lives in the address, so a view can be bookmarked or shared.

| Parameter | Screens | Values | Default |
|---|---|---|---|
| `range` | All | `30d`, `90d`, `6m`, `1y` | `90d` (omitted from the URL) |
| `platform` | Every screen except a resource page and **Usage** | `github`, `huggingface`, `patra`, `ghcr` | All platforms |
| `metric` | Overview | A metric id, such as `stars` or `views` | `stars` |
| `kind` | Resources | `container`, `dataset`, `model`, `package`, `repository` | All |
| `kind` | Models | `dataset` | Models |
| `sort` | Resources | A metric id | `stars` |
| `sort` | Models | `downloaded`, `name`, `updated` | Most deployed |
| `category` | Models | A Patra category, lowercased | All |

Metric ids are listed in [Metrics](metrics.md).

## Overview (`/`)

| Part | Contents |
|---|---|
| Title line | Platform in view, resource count, range and its dates |
| Tiles | One per metric with data in view: the sum of each resource's newest reading, with a sparkline. Under the value, the period it covers: *Total now* or *Last 14 days* or *Last 30 days*. A total's change is a count, such as *+51*. A window's change is a percentage. Under **All platforms** each tile names its platform. Hover **Deployments** for what it counts. Click a tile to chart that metric |
| **Lifetime** | Running totals for views, clones, downloads and pulls, each named by platform under **All platforms**. A message appears when only these totals exist for the range |
| Chart | The selected metric over the range, split by platform. Hover for values. **Show data table** lists them |
| **Catalog** | Resources in view counted by kind and by platform |
| **Resources** | Resources reporting the selected metric, largest first, 10 per page. **See every resource** opens the Resources screen |
| Footer | *About these figures* and the NSF acknowledgment |

## Models (`/models`)

| Part | Contents |
|---|---|
| Title line | Count of models or datasets, total deployments, total lifetime downloads |
| **Models · Datasets** | Switches between model cards and dataset cards |
| Search | Matches names, descriptions and authors |
| Category | Appears when Patra cards carry categories |
| Sort | **Most deployed**, **Most downloaded**, **Name**, **Recently updated** |
| Card | Name, platform, author, year, version, description, details, usage figures. **Also on** links to the same artifact on another registry |

A card with no Patra description says *No description in Patra.* A Hugging Face card with no Patra
record says *A model on Hugging Face.*

## Resources (`/resources`)

| Part | Contents |
|---|---|
| Kind filter | **All**, **Containers**, **Datasets**, **Models**, **Packages**, **Repositories** |
| **Change and trend in** | The metric used for the Δ and Trend columns. Choosing one also sorts by it |
| Filter box | Matches name, platform or kind. Not kept in the URL |
| Table | Name and owner, platform, kind, the metric columns that kind reports, Δ, trend, **Last reading**. Click a header to sort. 20 rows per page |

## Resource page (`/resources/{id}`)

| Part | Contents |
|---|---|
| Heading | Name, platform, kind, owner, **Open on platform** |
| Schedule | **Collected every**, **Next collection**, **Tracked since** |
| Tiles and **Lifetime** | This resource's figures |
| Charts | One per metric that changed in the range, each with **Show data table**. Metrics that held one value are listed in a line, *Unchanged in the last 90 days: Forks (1)* |
| **Download CSV** | Every charted metric over the range, a row per reading date and a column per metric |
| **Releases** | Versions and their month |
| **Also registered as** | The same artifact on other registries, as recorded by Patra |

## Releases (`/releases`)

| Part | Contents |
|---|---|
| **Releases per month** | The last 12 months, whatever the range |
| **Recent releases** | Releases inside the range, newest first. Filter by resource or version |

Release dates are recorded to the month.

## Usage (`/usage`)

| Part | Contents |
|---|---|
| **Opened** or **Used** | Services opened in the portal, or really used, such as a submitted job |
| **Signed in** or **Signed out** | Verified Tapis users, or signed-out visits to public pages. Signed out is not verified and is never added to signed in |
| **Total · Daily · Weekly · Monthly** | A running total over the range, or counts per day, ISO week or month. Default **Total** |
| Chart | The six largest services get a line each. The rest share **Everything else** |
| Table | Every listed service, with its four totals over the range and **Used per open**: the signed-in uses as a share of opens, at most 100%. — for a service that never reports a use. Signed-out columns show — for private services |
| **Download CSV** | The table as a spreadsheet file, named for the range |
| Before any service is listed | *Usage appears here once an administrator lists the portal's services.* |
| **Sign-ins** | How people sign in to the portal, once Tapis has reported a day. **By kind** (**TACC**, **Institution**, **Globus ID**) or **By source**, shown as **Total · Daily · Weekly · Monthly**. By source, the five largest sources get a line each. Sources and kinds under five people a day count as *Other*. Google, GitHub and ORCID sign-ins are left out |
| **Organizations** | Signed-in visits by the organization of each account. **All services** or one service, and **Opened** or **Used** |
| **By type** | A bar per type, plus **Not classified yet**. TACC-issued accounts show as **Texas Advanced Computing Center**, typed Academia |
| Organizations table | **Organization**, **Type**, **Opened**, **Used**, and **Top services** when showing all services |
| **Other organizations** | Each day on which fewer than 5 people from an organization opened or used a service, merged. Administrators see each organization in full |

Each visitor counts once per service a day, so totals are user-days, not distinct people.

#icicle-insights# #Reference# #Reader#
