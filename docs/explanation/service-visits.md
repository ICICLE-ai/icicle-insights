# Service visits

Why visits are counted the way they are, and what each figure can and cannot prove. For
administrators and developers, and anyone asked how far the Usage page can be trusted.

## A browser cannot keep a secret

The portal is a React app. Anything it is given at build time ends up in the JavaScript every
visitor downloads. A service token placed there would be readable by anyone, so none is handed out.

Visits use what the browser already carries instead: the visitor's own Tapis token. Insights
checks its signature, expiry and tenant, exactly as it does for administrators.

TapisUI keeps that token in the `X-Tapis-Token` cookie, set for the whole tenant domain. So the
portal and every app served under `icicleai.tapis.io`, Insights included, can send it.

## What a forged visit can do

Anyone can send a request with `curl`. What decides the outcome is the token.

- **No token:** refused, unless the service is a public page.
- **A made-up or altered token:** the signature fails, so it is refused.
- **A real account, scripted:** counted once per service a day, as one real visit would be.

So every signed-in figure is a real ICICLE account, counted at most once a service a day. Faking
many would take many real accounts.

## Origin is a filter, not the guard

Every visit must come from a listed site: the portal, a listed app or the dashboard itself. That stops another
website from posting through its own visitors' browsers. A script can set any `Origin`, which is
why the token, not the origin, decides what counts.

## Signed out is kept apart

Public pages such as Insights and the Training Catalog are open to signed-out visitors. Those
visits have no token, so they are counted once per network address a day. Someone with many
addresses can inflate them. They are shown on request, labelled, and never added to the
signed-in figures.

## Nothing names a visitor

Counting once a day needs to recognise a repeat. Insights hashes the visitor with a random key
made for that day, and keeps the result in Valkey for two days. The key expires with it. After
that not even the server can tell whether yesterday's visitor came back.

The database holds only daily counts per service and organization. No username, token or
address is stored, so none can appear in a backup.

## Organizations come from the sign-in

People who sign in through their institution get usernames like `ada@osu.edu`. Insights keeps
only `osu.edu`. The domain is part of a token Insights has already verified, so the institution
vouched for it and a visitor cannot claim another one.

Subdomains are dropped, so a department counts as its university. Where an institution's domain
ends is read from the Public Suffix List. A hospital at `smatteo.pv.it` stays itself instead of
merging into `pv.it`, the province of Pavia. A domain that is only a suffix counts as Unknown.
Rows filed under a bare suffix before this cannot be split again, since only the domain was kept.

Accounts TACC issues have no `@`, so they count under the Texas Advanced Computing Center,
whoever holds them.

Sign-ins through Google, GitHub or ORCID name no institution either, and those options are going
away. Their visits are stored but left out of every figure, per service and per organization.

Visits store the domain, not a name. Administrators name domains separately, and a name applies
to past visits too. Classifying can lag behind counting without losing anything.

## Small organizations are merged

A count can identify someone when few people share the label. "One visit from a five-person
company" is nearly a name. So the public view moves each day on which fewer than five people from
an organization opened or used a service into one row, Other organizations. Administrators see
each organization in full.

The check is per day, not over the range. Over the range, one person who visited on five days
would be named. Moving the start date a day at a time would then date each visit. The totals by
type are built after this merge, so they give nothing away either.

## Nothing is stored as text

A visit names a service by its portal id, and only listed ids are accepted. The event is
`opened` or `used`. Bodies are capped at 1 KB and every query binds its values. A request cannot
place text in the database or on the dashboard.

## Opened is not used

Opening a page shows that someone looked. Some services, such as a job submission form, are only
used when the form is sent. Those can also post `used`. The gap between the two shows which
services draw attention but not work.

## Totals are user-days

A person who opens a service on three days counts three times in a 90-day total. Distinct people
over a range would need the server to remember them across days, which is exactly what the daily
key prevents.

#icicle-insights# #Explanation# #Administrator# #Developer#
