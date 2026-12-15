# Portal sign-ins

Why sign-in counts arrive the way they do and what the dashboard can and cannot say with them. For
administrators and developers working on the Tapis side or on Insights.

## Tapis counts, Insights stores

Insights never sees who signed in. Tapis already has every sign-in in its own logs, so it does the
counting. Once a day it posts one total per source. A post holds a source's kind, its name and two
numbers. Nothing in it can name a person, so nothing in Insights can leak one.

A source is identified by its kind and its name together. Tapis has no stable identifier it could
share for an institution, and the name is what a reader wants to see. Two spellings of one
institution become two sources. That is fixed in Tapis, where the names come from.

## A day is replaced, never added to

Each post carries a whole day. Insights deletes what it held for that day and stores the new
counts, all in one transaction. Sending the same day twice leaves the same rows.

That is what makes the schedule simple. The cron job resends the last three days on every run, so
a run that fails is repaired by the next one. A late correction from Tapis replaces the wrong
figure instead of adding to it. Today is refused because it is not over. A partial count would show
a dip that never happened.

## A quiet day is not a missing day

Every accepted post marks its day as reported, even with no sources. A reported day with no
sign-ins is zero. A day Tapis never sent is unknown. The chart draws zero for the first. It
draws no point for the second, so a broken cron job never looks like nobody signed in.

## Small sources become Other

The dashboard is public. A source with one person a day could identify that person to anyone
who knows they work there. So the read folds any source with fewer than five people on a day into
*Other* for that day. The rule runs in the query, and the names never leave the database.

The view by kind follows the same rule. A kind such as TACC is in practice one source, so a kind
with fewer than five people on a day is folded into *Other* too. Otherwise the kind view would
show a count the source view had hidden.

A source can be named on a busy day and folded on a quiet one. Its line then drops on the quiet
day while *Other* rises by the same amount. The total stays right.

Google, GitHub and ORCID sign-ins are stored but never read back. They are left out before any
folding, so they do not swell *Other* either.

## Only the sign-ins token may post

Sign-ins describe the portal as a whole, so they belong to no resource. They are posted with a
token of their own, issued under **Service tokens** with **Issue sign-ins token**.

A metrics token is refused even though it is a valid credential. It was issued to report one
resource, and sign-ins would let it put any text on the public chart. The sign-ins token is
refused on the metrics route because it belongs to no resource it could report.

An earlier design filed sign-ins under a portal resource named by `LOGIN_RESOURCE_ID`. Every
resource is collected from its account's platform, and the portal has nothing to collect, so that
resource failed every sweep.

## People are counted per source

`uniqueUsers` is distinct people within one source on one day. Adding two sources together counts
someone who used both twice. That is rare, since most people have one way in, but it means a
kind's figure is an upper bound on the people behind it. Sign-ins add up exactly.

## Why kinds are text

The kinds are stored as text with a check rather than a PostgreSQL enum. Tapis may drop the
Google, GitHub and ORCID sign-ins later. A check constraint is one statement to change. An enum
value can never be removed.

#icicle-insights# #Explanation# #Administrator# #Developer#
