# Count portal service visits

How to count which ICICLE services people open and use from the portal. For administrators who
keep the service list and developers who change the portal.

Why it works this way is in [Service visits](../explanation/service-visits.md).

## 1. Allow the portal's origin

Set `VISIT_ORIGINS` on the API, then redeploy.

```bash
VISIT_ORIGINS=https://icicleai.tapis.io
```

The dashboard's own origin is always accepted. See [Configuration](../reference/configuration.md).

## 2. List each service

1. In the console, open **Portal services** and click **Add service**.
2. Set **Portal id** to the id in the portal's `registerService` call, such as `smart-labeler`.
3. Type a **Name**. Pick the catalog **Resource** if there is one.
4. Tick **Public page** only if signed-out visitors can open it, such as `insights`.

To list many at once, click **Import list** and paste one line per service:

```text
insights,public,Insights
training-catalog,public,Training Catalog
smart-labeler,private,Smart Labeler
```

Visits to a service that is not listed are refused.

## 3. Post an `opened` visit when a service mounts

In the ICICLE TapisUI extension, wrap each registered page once:

```tsx
fetch('https://insights.pods.icicleai.tapis.io/api/visits', {
  method: 'POST',
  keepalive: true,
  headers: {
    'Content-Type': 'application/json',
    ...(jwt ? { Authorization: `Bearer ${jwt}` } : {})
  },
  body: JSON.stringify({ service: 'smart-labeler', event: 'opened' })
}).catch(() => {});
```

`jwt` is the user's Tapis token from `useTapisConfig()`. Send the request without it when the
visitor is signed out.

## 4. Optionally post `used` where real use happens

Send the same request with `"event": "used"`, for example after a job is submitted.

An app served under `icicleai.tapis.io` can report its own visits instead, without a portal
change. See [Report visits from your app](report-visits-from-your-app.md).

## Check it worked

Each request answers `204`. The service appears on **Usage** with today's count.

#icicle-insights# #How-To# #Administrator# #Developer#
