# Report portal sign-ins

How to have Tapis post the ICICLE portal's daily sign-in counts by source. For administrators who
issue the token and developers who write the cron job.

Why the endpoint works this way is in [Portal sign-ins](../explanation/portal-sign-ins.md).

## 1. Give the portal a resource and a token

1. In the console, add a resource for the portal with **Kind** set to *service*.
2. Set `LOGIN_RESOURCE_ID` on the API to that resource's ID, then redeploy. Posts for any
   other resource are refused with `403`.
3. [Issue a service token](issue-a-service-token.md) for it.
4. Hand the token and the resource's ID to the cron job's secret store.

## 2. Post each completed day

Run once a day at 00:30 UTC. Send each of the last three completed UTC days, one request per day.

```bash
curl -X POST "https://insights.pods.icicleai.tapis.io/api/resources/$RESOURCE_ID/logins" \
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
