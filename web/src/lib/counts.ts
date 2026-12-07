import type { Point } from '#lib/data/types.ts';

/**
 * How a chart of daily counts is drawn: as a running total, or as counts per interval.
 *
 * Counts, unlike the gauges on the rest of the dashboard, add up: a week is the sum of its days.
 * So every view is derived here from the one daily series the API returns.
 */
export type CountView = 'total' | 'day' | 'week' | 'month';

export const COUNT_VIEWS: { value: CountView; label: string }[] = [
	{ value: 'total', label: 'Total' },
	{ value: 'day', label: 'Daily' },
	{ value: 'week', label: 'Weekly' },
	{ value: 'month', label: 'Monthly' }
];

/** The Monday starting the ISO week of a `YYYY-MM-DD` day, UTC. */
function weekStart(day: string): string {
	const date = new Date(`${day}T00:00:00Z`);
	const sinceMonday = (date.getUTCDay() + 6) % 7;
	date.setUTCDate(date.getUTCDate() - sinceMonday);
	return date.toISOString().slice(0, 10);
}

/**
 * Re-expresses daily counts in `view`.
 *
 * - `total`: a running sum from the first day, so the last point is the range's total.
 * - `week` and `month`: one point per period, dated on the period's first day and summing its
 *   days. A period cut off by the range sums only the days inside it.
 */
export function countsIn(view: CountView, daily: readonly Point[]): Point[] {
	if (view === 'day') return [...daily];
	if (view === 'total') {
		let sum = 0;
		return daily.map((p) => ({ t: p.t, v: (sum += p.v) }));
	}

	const period = view === 'week' ? weekStart : (day: string) => `${day.slice(0, 7)}-01`;
	const sums = new Map<string, number>();
	for (const p of daily) sums.set(period(p.t), (sums.get(period(p.t)) ?? 0) + p.v);
	return [...sums].map(([t, v]) => ({ t, v }));
}
