# Report visits from your app

How an ICICLE app counts its own visits on Insights. For developers of apps served under
`icicleai.tapis.io`, framed in the portal or not. Insights does this itself in
[`web/src/lib/visits.ts`](../../web/src/lib/visits.ts).

Why it is safe without a secret is in [Service visits](../explanation/service-visits.md).

## 1. Get your app listed

Ask an Insights administrator to:

1. Add your app under **Portal services**. Its **Portal id** is your service's id in the portal,
   such as `smart-labeler`. Tick **Public page** only if signed-out visitors can open it.
2. Add your app's origin to `VISIT_ORIGINS`, such as
   `https://smartlabelerdetection.pods.icicleai.tapis.io`.

Insights refuses visits to an unlisted service or from an unlisted origin.

## 2. Choose your "used" moment

Pick the one action that means someone got something out of your app. Examples are a submitted
job, a sent chat message or a finished upload. Insights uses opening a resource's page.

## 3. Add the reporter

TapisUI sets the visitor's token in the `X-Tapis-Token` cookie for the whole tenant. Your app
reads it there and sends it with the visit.

```js
const INSIGHTS_VISITS = 'https://insights.pods.icicleai.tapis.io/api/visits';
const SERVICE_ID = 'smart-labeler'; // your portal id

function tapisToken() {
  const match = document.cookie.match(/(?:^|;\s*)X-Tapis-Token=([^;]*)/);
  return match ? decodeURIComponent(match[1]) : null;
}

export function reportVisit(event) {
  const token = tapisToken();
  fetch(INSIGHTS_VISITS, {
    method: 'POST',
    keepalive: true,
    headers: {
      'Content-Type': 'application/json',
      ...(token ? { Authorization: `Bearer ${token}` } : {})
    },
    body: JSON.stringify({ service: SERVICE_ID, event })
  }).catch(() => {});
}
```

## 4. Call it

1. Call `reportVisit('opened')` once when your app loads.
2. Call `reportVisit('used')` at the moment you chose in step 2.

Calling either more often is harmless. Insights counts each person once per event per day. If the
portal also reports your page opening, the same person still counts once.

## Check it worked

Each request answers `204`, and your app appears on **Usage** with today's count. Otherwise:

| Status | Cause |
|---|---|
| `400` | The service is not listed |
| `401` | Signed out on a service that is not a public page |
| `403` | The origin is not in `VISIT_ORIGINS` |

The full contract is under Visits in the [HTTP API](../reference/http-api.md).

#icicle-insights# #How-To# #Developer#
