import { goto } from '$app/navigation';
import { page } from '$app/state';
import type { Platform } from '#lib/api/types.ts';
import { isoDay } from '#lib/data/daily.ts';
import type { Scope } from '#lib/data/types.ts';
import { PLATFORMS } from '#lib/format.ts';

/**
 * The filters, kept in the URL rather than in memory.
 *
 * A dashboard view people want to share ("GitHub, last 90 days") is then just a link, the back
 * button undoes a filter change, and a reload lands on the same view. Every screen reads the scope
 * from here, so all of them agree on what is being shown.
 */

/**
 * The date ranges every screen offers.
 *
 * `label` names a range on its own ("Year to date"); `phrase` fits inside a sentence ("change
 * over this year so far"). The rolling ranges count back from today; Year to date starts on
 * 1 January, UTC, like every day here.
 */
export const RANGES = [
	{ id: '30d', short: '30d', label: 'Last 30 days', phrase: 'the last 30 days', days: 30 },
	{ id: '90d', short: '90d', label: 'Last 90 days', phrase: 'the last 90 days', days: 90 },
	{ id: '6m', short: '6m', label: 'Last 6 months', phrase: 'the last 6 months', days: 182 },
	{ id: '1y', short: '1y', label: 'Last year', phrase: 'the last year', days: 365 },
	{ id: 'ytd', short: 'YTD', label: 'Year to date', phrase: 'this year so far', days: null },
	{ id: 'all', short: 'All', label: 'All time', phrase: 'all time', days: null }
] as const;

export type RangeID = (typeof RANGES)[number]['id'];

const DEFAULT_RANGE: RangeID = '90d';

/**
 * Where All time starts: ICICLE's founding, so nothing the institute did is left out.
 *
 * Series begin on the first day anything in scope has a value, so the years before collection
 * began draw nothing rather than a flat line.
 */
export const ALL_TIME_FROM = '2021-11-01';

/** The widest span the API accepts, in days, as `InsightsController.maxSpanDays` sets it. */
export const MAX_SPAN_DAYS = 3653;

const DAY_MS = 86_400_000;

export function rangeID(): RangeID {
	const value = page.url.searchParams.get('range');
	return RANGES.some((range) => range.id === value) ? (value as RangeID) : DEFAULT_RANGE;
}

const current = () => RANGES.find((range) => range.id === rangeID())!;

/** The range inside a sentence: "over {rangePhrase()}" reads "over the last 90 days". */
export function rangePhrase(): string {
	return current().phrase;
}

/** The range on its own, as a heading or list item reads it: "Last 90 days". */
export function rangeLabel(): string {
	return current().label;
}

/** The first and last day of a range ending `now`, both `YYYY-MM-DD` in UTC. */
export function rangeDays(id: RangeID, now: number = Date.now()): { from: string; to: string } {
	const to = isoDay(now);
	const range = RANGES.find((r) => r.id === id)!;
	let from: string;
	if (range.days !== null) from = isoDay(now - (range.days - 1) * DAY_MS);
	else if (id === 'ytd') from = `${to.slice(0, 4)}-01-01`;
	else from = ALL_TIME_FROM;
	// Never wider than the API allows; All time would outgrow it after ten years.
	const earliest = isoDay(now - (MAX_SPAN_DAYS - 1) * DAY_MS);
	return { from: from < earliest ? earliest : from, to };
}

export function platformParam(): Platform | null {
	const value = page.url.searchParams.get('platform');
	return value && value in PLATFORMS ? (value as Platform) : null;
}

/** The scope for data calls. A resource page passes its own id; other pages leave it null. */
export function scope(resourceID: string | null = null): Scope {
	const { from, to } = rangeDays(rangeID());
	return { from, to, platform: resourceID ? null : platformParam(), resourceID };
}

/** Longer ranges plot weekly points; a year of daily points is noise at chart width. */
export function bucketFor(scope: Scope): 'day' | 'week' {
	const days = (Date.parse(scope.to) - Date.parse(scope.from)) / 86_400_000 + 1;
	return days > 120 ? 'week' : 'day';
}

/** Sets or clears query parameters on the current page without adding a scroll jump. */
export function setParams(values: Record<string, string | null>): Promise<void> {
	// A copy from `href`: SvelteKit 3 makes `page.url` readonly, and its type no longer passes
	// for a `URL`.
	const url = new URL(page.url.href);
	for (const [key, value] of Object.entries(values)) {
		if (value === null || value === '') url.searchParams.delete(key);
		else url.searchParams.set(key, value);
	}
	if (url.searchParams.get('range') === DEFAULT_RANGE) url.searchParams.delete('range');
	// `reset: false` keeps focus and scroll where they are: SvelteKit 3 merged `keepFocus` and
	// `noScroll` into it. `replace` was `replaceState`.
	return goto(url, { replace: true, reset: false });
}

/** The current query string, for links between pages that should keep the filters. */
export function withScope(path: string, keep: string[] = ['range', 'platform']): string {
	const params = new URLSearchParams();
	for (const key of keep) {
		const value = page.url.searchParams.get(key);
		if (value) params.set(key, value);
	}
	const query = params.toString();
	return query ? `${path}?${query}` : path;
}
