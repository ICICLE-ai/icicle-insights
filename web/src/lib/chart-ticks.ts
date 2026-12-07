/**
 * Tick choices for charts of daily counts.
 *
 * d3 picks "nice" ticks without knowing what the values mean. Over a small range it returns
 * 0, 0.2, 0.4 … for counts and 12-hour steps for dates, which the formatters then print as
 * *0 0 0 1 1 1* and *Sep 21 Sep 21 Sep 22*. Both helpers keep only ticks a reader can tell apart.
 */

// LayerChart passes any scale; only those with ticks reach these charts' axes.
interface CountScale {
	ticks?(count?: number): number[];
}

interface TimeScale {
	ticks?(count?: number): Date[];
	domain(): Date[];
}

/** Whole-number ticks only: counts never sit between integers. */
export const countTicks =
	(count: number) =>
	(scale: CountScale): number[] =>
		(scale.ticks?.(count) ?? []).filter(Number.isInteger);

/**
 * Midnight-UTC ticks only, at most one per day. A domain of a single day still gets its one tick,
 * which d3 drops when the domain has no width.
 */
export const dayTicks =
	(count: number) =>
	(scale: TimeScale): Date[] => {
		const ticks = (scale.ticks?.(count) ?? []).filter(
			(d) => d.getUTCHours() === 0 && d.getUTCMinutes() === 0
		);
		if (ticks.length) return ticks;
		const [start] = scale.domain();
		return start ? [start] : [];
	};
