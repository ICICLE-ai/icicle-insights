<script lang="ts">
	import TableViewport from '#lib/components/table-viewport.svelte';
	import { Axis, Bar, Chart, Grid, Layer, type ChartState } from 'layerchart';
	import { scaleBand, type ScaleBand } from 'd3-scale';
	import { whole } from '#lib/format.ts';
	import { countTicks } from '#lib/chart-ticks.ts';

	/**
	 * Counts per period as columns on one baseline: ≤24px wide, 4px rounded tops, square at the
	 * base, one ink. LayerChart draws the scales, axes and bars. Each column's whole band is its own
	 * hover target and names its value, and the table view below repeats every value.
	 */
	let {
		data,
		label,
		unit,
		height = 200,
		color = 'var(--series-1)'
	}: {
		data: { key: string; label: string; value: number }[];
		label: string;
		unit: string;
		height?: number;
		color?: string;
	} = $props();

	// Columns shade from full colour at the top to a lighter base. Ids are page-global.
	const uid = $props.id();
	const gradientID = `columns-${uid}`;

	let width = $state(600);
	let active = $state<string | null>(null);
	let showTable = $state(false);
	let context = $state<ChartState<unknown, ScaleBand<string>>>();

	const padding = { top: 16, bottom: 24, left: 32, right: 8 };

	const band = $derived(context?.xScale.bandwidth?.() ?? 0);
	const bandX = (key: string) => (context ? context.xScale(key) : 0);
	const yAt = (v: number) => (context ? context.yScale(v) : 0);
	const plotHeight = $derived(height - padding.top - padding.bottom);

	// Label every nth period so axis text never overlaps, whatever the width.
	const labelEvery = $derived(
		Math.max(1, Math.ceil(data.length / Math.max(1, Math.floor((width - padding.left) / 48))))
	);
	const labelled = $derived(new Set(data.filter((_, i) => i % labelEvery === 0).map((d) => d.key)));
	const labelOf = $derived(new Map(data.map((d) => [d.key, d.label])));

	const activeDatum = $derived(data.find((d) => d.key === active) ?? null);
</script>

<div class="flex min-w-0 flex-col gap-2">
	<div class="relative w-full min-w-0" bind:clientWidth={width} style="height:{height}px">
		<Chart
			bind:context
			{data}
			x="key"
			y="value"
			xScale={scaleBand().paddingInner(0.25)}
			yDomain={[0, Math.max(1, ...data.map((d) => d.value))]}
			yNice={4}
			{padding}
			tooltipContext={false}
		>
			<Layer type="svg" role="img" aria-label={label}>
				<Grid y yTicks={countTicks(4)} classes={{ line: 'stroke-(--grid)' }} />
				<Axis
					placement="left"
					ticks={countTicks(4)}
					format={whole}
					rule={false}
					tickMarks={false}
					classes={{ tickLabel: 'numeric fill-muted-foreground text-[11px]' }}
				/>
				<Axis
					placement="bottom"
					ticks={(scale) => scale.domain().filter((key: string) => labelled.has(key))}
					format={(key: string) => labelOf.get(key) ?? key}
					rule={{ class: 'stroke-border' }}
					tickMarks={false}
					classes={{ tickLabel: 'fill-muted-foreground text-[11px]' }}
				/>
				<defs>
					<linearGradient id={gradientID} x1="0" y1="0" x2="0" y2="1">
						<stop offset="0%" stop-color={color} />
						<stop offset="100%" stop-color={color} stop-opacity="0.55" />
					</linearGradient>
				</defs>
				{#each data as d (d.key)}
					{#if d.value > 0}
						<Bar
							data={d}
							rounded="top"
							radius={4}
							insets={{ x: Math.max(0, (band - 24) / 2) }}
							fill="url(#{gradientID})"
							opacity={active && active !== d.key ? 0.45 : 1}
						/>
					{/if}
					<!-- The hit area is the whole band, full height: aiming at a 2px sliver of a small column is not a fair ask. -->
					<rect
						x={bandX(d.key)}
						y={0}
						width={band}
						height={plotHeight}
						fill="transparent"
						role="img"
						aria-label="{d.label}: {whole(d.value)} {unit}"
						tabindex="-1"
						onpointerenter={() => (active = d.key)}
						onpointerleave={() => (active = null)}
					/>
				{/each}
			</Layer>
		</Chart>
		{#if activeDatum}
			{@const cx = bandX(activeDatum.key) + band / 2 + padding.left}
			<div
				class="pointer-events-none absolute z-10 max-w-full rounded-md border bg-popover px-2 py-1 text-xs shadow-md"
				style="left:{Math.min(width - 110, Math.max(0, cx - 50))}px; top:{Math.max(
					0,
					yAt(activeDatum.value) + padding.top - 44
				)}px"
				role="status"
			>
				<span class="numeric font-semibold">{whole(activeDatum.value)}</span>
				<span class="text-muted-foreground">{unit} · {activeDatum.label}</span>
			</div>
		{/if}
	</div>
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
			<TableViewport {label} class="mt-2 max-h-72 max-w-sm border-0">
				<table class="numeric w-full text-xs">
					<caption class="sr-only">{label}</caption>
					<tbody>
						{#each data as d (d.key)}
							<tr class="border-t">
								<th scope="row" class="py-1 text-left font-normal">{d.label}</th><td
									class="py-1 text-right"
								>
									{whole(d.value)}
								</td>
							</tr>
						{/each}
					</tbody>
				</table>
			</TableViewport>
		{/if}
	</div>
</div>
