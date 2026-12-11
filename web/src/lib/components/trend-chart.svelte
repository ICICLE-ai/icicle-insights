<script lang="ts" module>
	import type { Point } from '#lib/data/types.ts';

	export interface TrendSeries {
		key: string;
		label: string;
		color: string;
		points: Point[];
	}
</script>

<script lang="ts">
	import TableViewport from '#lib/components/table-viewport.svelte';
	import { Area, Axis, Chart, Grid, Layer, Spline, type ChartState } from 'layerchart';
	import { scaleUtc } from 'd3-scale';
	import { compact, formatDate, formatShortDate, whole } from '#lib/format.ts';
	import { countTicks, dayTicks } from '#lib/chart-ticks.ts';

	/**
	 * Totals over time, one line per series on a single y-axis.
	 *
	 * LayerChart owns the scales, axes, grid and marks. The pointer and keyboard handling stay
	 * here: LayerChart's tooltip follows the pointer only, and this chart must also be readable
	 * with the arrow keys. Follows the dataviz mark specs: 2px lines, a 10% wash under a lone
	 * series, hairline grid, a crosshair that snaps to the nearest date and lists every series in
	 * one tooltip, direct end labels only while they don't collide, and a table view carrying every
	 * value so the tooltip is never the only way to read one.
	 */
	let {
		series,
		label,
		height = 260
	}: { series: TrendSeries[]; label: string; height?: number } = $props();

	// Gradient ids are page-global, and a page can hold several charts.
	const uid = $props.id();
	const gradientID = `trend-${uid}`;

	let width = $state(640);
	let hover = $state<number | null>(null);
	let showTable = $state(false);
	let context = $state<ChartState>();

	const drawn = $derived(series.filter((s) => s.points.length > 0));
	const times = $derived([...new Set(drawn.flatMap((s) => s.points.map((p) => p.t)))].sort());
	const single = $derived(drawn.length === 1);

	const toDate = (t: string) => new Date(`${t}T00:00:00Z`);
	const rows = (s: TrendSeries) => s.points.map((p) => ({ date: toDate(p.t), value: p.v }));

	// End labels: the value for a lone series, the series name when there are a few. Dropped as
	// soon as two would sit closer than a line of text, because nudging them apart detaches them
	// from their lines; the legend and tooltip carry identity then.
	const endLabels = $derived.by(() => {
		if (width < 480 || drawn.length === 0 || drawn.length > 4) return [];
		return drawn.map((s) => ({ s, last: s.points[s.points.length - 1] }));
	});

	const padding = $derived({
		top: 12,
		bottom: 26,
		left: 44,
		right: endLabels.length ? (single ? 56 : 104) : 12
	});

	// From zero: these are counts, and a baseline anywhere else exaggerates small changes.
	const yMax = $derived(Math.max(1, ...drawn.flatMap((s) => s.points.map((p) => p.v))));
	const xDomain = $derived(
		times.length ? [toDate(times[0]), toDate(times[times.length - 1])] : [new Date(), new Date()]
	);

	const xAt = (t: string) => (context ? context.xScale(toDate(t)) : 0);
	const yAt = (v: number) => (context ? context.yScale(v) : 0);

	const labelsCollide = $derived.by(() => {
		const ys = endLabels.map(({ last }) => yAt(last.v)).sort((a, b) => a - b);
		return ys.some((value, i) => i > 0 && value - ys[i - 1] < 14);
	});

	const plotWidth = $derived(width - padding.left - padding.right);
	const xTicks = $derived(dayTicks(Math.max(2, Math.floor(plotWidth / 110))));

	/** The value each series held at a date, carried from its last point on or before it. */
	function valueAt(s: TrendSeries, t: string): number | null {
		let value: number | null = null;
		for (const p of s.points) {
			if (p.t > t) break;
			value = p.v;
		}
		return value;
	}

	function nearestIndex(clientX: number, rect: DOMRect): number {
		const target = clientX - rect.left - padding.left;
		let best = 0;
		let bestDistance = Infinity;
		times.forEach((t, i) => {
			const distance = Math.abs(xAt(t) - target);
			if (distance < bestDistance) {
				best = i;
				bestDistance = distance;
			}
		});
		return best;
	}

	function onKey(event: KeyboardEvent) {
		if (!times.length) return;
		if (event.key === 'ArrowLeft' || event.key === 'ArrowRight') {
			event.preventDefault();
			const step = event.key === 'ArrowLeft' ? -1 : 1;
			hover = Math.min(times.length - 1, Math.max(0, (hover ?? times.length - 1) + step));
		} else if (event.key === 'Escape') {
			hover = null;
		}
	}

	const hoverT = $derived(hover === null ? null : times[hover]);
	const tooltipRows = $derived(
		hoverT === null
			? []
			: drawn
					.map((s) => ({ s, v: valueAt(s, hoverT) }))
					.filter((row) => row.v !== null)
					.sort((a, b) => b.v! - a.v!)
	);
</script>

<div class="flex min-w-0 flex-col gap-3">
	{#if drawn.length > 1}
		<ul class="flex flex-wrap gap-x-4 gap-y-1 text-xs" aria-label="Legend">
			{#each drawn as s (s.key)}
				<li class="flex items-center gap-1.5 text-muted-foreground">
					<span class="inline-block h-0.5 w-3 rounded-full" style="background:{s.color}"
					></span>{s.label}
				</li>
			{/each}
		</ul>
	{/if}

	<div class="relative w-full min-w-0" bind:clientWidth={width}>
		{#if times.length === 0}
			<div
				class="flex items-center justify-center text-sm text-muted-foreground"
				style="height:{height}px"
			>
				No readings in this range.
			</div>
		{:else}
			<!-- The chart is a keyboard control (arrow keys walk the dates), so it takes focus and
			     listens; Svelte's check doesn't know role="application" makes it interactive. -->
			<!-- svelte-ignore a11y_no_noninteractive_tabindex, a11y_no_noninteractive_element_interactions -->
			<div
				role="application"
				aria-roledescription="chart"
				aria-label="{label}. Use the left and right arrow keys to read values by date."
				tabindex="0"
				class="rounded-md outline-none focus-visible:ring-3 focus-visible:ring-ring/50"
				style="height:{height}px"
				onpointermove={(e) =>
					(hover = nearestIndex(e.clientX, e.currentTarget.getBoundingClientRect()))}
				onpointerleave={() => (hover = null)}
				onkeydown={onKey}
				onblur={() => (hover = null)}
			>
				<Chart
					bind:context
					x="date"
					y="value"
					xScale={scaleUtc()}
					{xDomain}
					yDomain={[0, yMax]}
					yNice={4}
					{padding}
					tooltipContext={false}
				>
					<Layer type="svg">
						<Grid
							y={{ class: 'stroke-(--grid)' }}
							yTicks={countTicks(4)}
							classes={{ line: 'stroke-(--grid)' }}
						/>
						<Axis
							placement="left"
							ticks={countTicks(4)}
							format={compact}
							rule={false}
							tickMarks={false}
							classes={{ tickLabel: 'numeric fill-muted-foreground text-[11px]' }}
						/>
						<Axis
							placement="bottom"
							ticks={xTicks}
							format={formatShortDate}
							rule={{ class: 'stroke-border' }}
							tickMarks={false}
							classes={{ tickLabel: 'fill-muted-foreground text-[11px]' }}
						/>

						<!-- One line on its own gets a wash that fades toward the axis: it gives the
							area weight without hiding the gridlines. Several lines stay bare, since
							stacked washes would muddy each other. -->
						{#if single}
							<defs>
								<!-- Ids by position, not key: a key such as a sign-in source's name can hold
									spaces, and an unquoted url(#…) with a space draws nothing. -->
								{#each drawn as s, i (s.key)}
									<linearGradient id="{gradientID}-{i}" x1="0" y1="0" x2="0" y2="1">
										<stop offset="0%" stop-color={s.color} stop-opacity="0.32" />
										<stop offset="100%" stop-color={s.color} stop-opacity="0.02" />
									</linearGradient>
								{/each}
							</defs>
						{/if}
						{#each drawn as s, i (s.key)}
							{#if single}
								<Area data={rows(s)} y0={() => 0} fill="url(#{gradientID}-{i})" />
							{/if}
							<Spline
								data={rows(s)}
								stroke={s.color}
								class="fill-none"
								stroke-width="2"
								stroke-linejoin="round"
								stroke-linecap="round"
							/>
						{/each}

						{#if !labelsCollide}
							{#each endLabels as { s, last } (s.key)}
								<circle
									cx={xAt(last.t)}
									cy={yAt(last.v)}
									r="4"
									fill={s.color}
									stroke="var(--card)"
									stroke-width="2"
								/>
								<text
									x={xAt(last.t) + 9}
									y={yAt(last.v)}
									dy="0.32em"
									class="fill-foreground text-[11px] font-medium"
								>
									{single ? compact(last.v) : s.label}
								</text>
							{/each}
						{/if}

						{#if hoverT !== null}
							<line
								x1={xAt(hoverT)}
								x2={xAt(hoverT)}
								y1={0}
								y2={height - padding.top - padding.bottom}
								stroke="var(--muted-foreground)"
								stroke-width="1"
							/>
							{#each tooltipRows as row (row.s.key)}
								<circle
									cx={xAt(hoverT)}
									cy={yAt(row.v!)}
									r="4"
									fill={row.s.color}
									stroke="var(--card)"
									stroke-width="2"
								/>
							{/each}
						{/if}
					</Layer>
				</Chart>
			</div>

			{#if hoverT !== null}
				{@const left = xAt(hoverT) + padding.left}
				<div
					class="pointer-events-none absolute top-2 z-10 max-w-full rounded-lg border bg-popover px-3 py-2 text-xs text-popover-foreground shadow-md"
					style="left:{Math.max(
						0,
						Math.min(width - Math.min(240, width), left + 12)
					)}px; width:{Math.min(240, width)}px"
					role="status"
				>
					<div class="mb-1 text-muted-foreground">{formatDate(hoverT)}</div>
					{#each tooltipRows as row (row.s.key)}
						<div class="flex items-center gap-2">
							<span class="inline-block h-0.5 w-3 rounded-full" style="background:{row.s.color}"
							></span>
							<span class="numeric font-semibold">{whole(row.v)}</span>
							<span class="truncate text-muted-foreground">{row.s.label}</span>
						</div>
					{/each}
				</div>
			{/if}
		{/if}
	</div>

	{#if times.length}
		<div>
			<button
				type="button"
				class="text-xs text-muted-foreground underline-offset-4 hover:text-foreground hover:underline"
				onclick={() => (showTable = !showTable)}
				aria-expanded={showTable}
			>
				{showTable ? 'Hide data table' : 'Show data table'}
			</button>
			{#if showTable}
				<TableViewport {label} class="mt-2 max-h-72">
					<table class="numeric w-full text-xs">
						<caption class="sr-only">{label}</caption>
						<thead class="sticky top-0 bg-muted">
							<tr>
								<th scope="col" class="px-3 py-1.5 text-left font-medium">Date</th>
								{#each drawn as s (s.key)}
									<th scope="col" class="px-3 py-1.5 text-right font-medium">{s.label}</th>
								{/each}
							</tr>
						</thead>
						<tbody>
							{#each [...times].reverse() as t (t)}
								<tr class="border-t">
									<th scope="row" class="px-3 py-1 text-left font-normal">{formatDate(t)}</th>
									{#each drawn as s (s.key)}
										<td class="px-3 py-1 text-right">{whole(valueAt(s, t))}</td>
									{/each}
								</tr>
							{/each}
						</tbody>
					</table>
				</TableViewport>
			{/if}
		</div>
	{/if}
</div>
