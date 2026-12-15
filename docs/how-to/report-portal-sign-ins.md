# Report portal sign-ins

How to have Tapis post the ICICLE portal's daily sign-in counts by source. For administrators who
issue the token and developers who write the cron job.

Why the endpoint works this way is in [Portal sign-ins](../explanation/portal-sign-ins.md).

## 1. Issue the sign-ins token

1. In the console, open **Service tokens** and click **Issue sign-ins token**.
2. Type a **Deployment label**, such as *tapis cron*, and set **Lifetime in days**.
3. Click **Issue token**, then **Copy token**. It is not shown again.
4. Hand the token to the cron job's secret store.

The sign-ins token belongs to no resource. Issuing a new one revokes the previous one.

## 2. Post each completed day

Run once a day at 00:30 UTC. Send each of the last three completed UTC days, one request per day.

```bash
curl -X POST "https://insights.pods.icicleai.tapis.io/api/logins" \
  -H "Authorization: Bearer $INSIGHTS_TOKEN" \
  -H "Content-Type: application/json" \
  -d '{
    "day": "2026-12-06",
    "sources": [
      {"kind": "tacc", "name": "TACC", "logins": 20, "uniqueUsers": 14},
      {"kind": "institution", "name": "Ohio State University", "logins": 9, "uniqueUsers": 7},
      {"kind": "social", "name": "ORCID", "logins": 3, "uniqueUsers": 2}
    ]
  }'
```

- `kind` is `tacc`, `institution`, `globus_id` or `social`.
- List each kind and name once. Leave out sources nobody used.
- `uniqueUsers` is from 1 to `logins`. `logins` is at most 10,000,000.
- A `name` is at most 200 characters, with no invisible or control characters.
- Retry only on `409`. A `400` names a rule the post breaks, and resending it fails the same way.
- Send `"sources": []` for a day with no sign-ins. That records zero.
- Resending a day replaces it, so retries are safe.

## 3. Backfill the history once

Post every day of the last two years, oldest first. Stay under 60 requests a minute, for example
one per second. Two years take about 13 minutes.

## Check it worked

A `200` answers with the day, its source count and its sign-in total. **Usage** then
shows a **Sign-ins** card. Every response is listed in the [HTTP API](../reference/http-api.md).

#icicle-insights# #How-To# #Administrator# #Developer#
