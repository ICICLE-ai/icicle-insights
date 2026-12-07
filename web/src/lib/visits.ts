import { api } from '#lib/api/client.ts';
import { auth } from '#lib/auth.svelte.ts';

/**
 * How this dashboard counts its own visits: the worked example of the visit protocol.
 *
 * Any ICICLE app served under the tenant's domain can do the same, as
 * docs/how-to/report-visits-from-your-app.md shows. The app reads the visitor's Tapis token from the
 * `X-Tapis-Token` cookie, which TapisUI sets for the whole tenant, and posts it with the visit.
 * No Insights credential is needed, so there is nothing to keep secret in the browser.
 */

/** This dashboard's portal id, as listed under Portal services. */
const SERVICE_ID = 'insights';

/**
 * How long to wait for a token that is not in the cookie yet.
 *
 * Embedded in TapisUI, the token can also arrive by `postMessage` after the page starts. Waiting
 * briefly counts that viewer as signed in rather than as an anonymous visitor.
 */
const TOKEN_WAIT_MS = 2000;

export type VisitEvent = 'opened' | 'used';

/**
 * Reports one visit, signed in when a token is held. Returns a cleanup for `onMount`.
 *
 * Fire and forget: a refusal, such as the service not being listed yet, never reaches the page.
 * Calling it again is harmless, because Insights counts each person once per event per day.
 *
 * It initializes `auth` itself. A child page's `onMount` runs before the layout's, so on a direct
 * load the layout has not read the cookie yet when a page reports `used`.
 */
export function reportVisit(event: VisitEvent): () => void {
	auth.initialize();
	const send = () => {
		api('/visits', { method: 'POST', body: { service: SERVICE_ID, event } }).catch(() => {});
	};
	if (auth.token) {
		send();
		return () => {};
	}
	const timer = setTimeout(send, TOKEN_WAIT_MS);
	return () => clearTimeout(timer);
}
