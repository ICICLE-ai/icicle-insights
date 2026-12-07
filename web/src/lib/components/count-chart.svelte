<script lang="ts">
	import * as ToggleGroup from '#lib/components/ui/toggle-group/index.ts';
	import TrendChart, { type TrendSeries } from '#lib/components/trend-chart.svelte';
	import { COUNT_VIEWS, countsIn, type CountView } from '#lib/counts.ts';

	/**
	 * Daily counts drawn as a running total first, then per day, week or month on request.
	 *
	 * Total leads because the question people bring is "how many so far": the end of each line
	 * answers it, and the slope shows when it grew. The interval views answer "when", and share
	 * the same lines and colours so switching never repaints the chart.
	 */
	let {
		series,
		label,
		height = 260
	}: {
		/** One line per group, each point a day's count. */
		series: TrendSeries[];
		label: string;
		height?: number;
	} = $props();

	let view = $state<CountView>('total');

	const shown = $derived(series.map((s) => ({ ...s, points: countsIn(view, s.points) })));
	const viewLabel = $derived(COUNT_VIEWS.find((v) => v.value === view)?.label ?? '');
</script>

<div class="flex min-w-0 flex-col gap-3">
	<ToggleGroup.Root
		type="single"
		variant="outline"
		size="sm"
		value={view}
		onValueChange={(value) => value && (view = value as CountView)}
		aria-label="Show as"
		class="self-start"
	>
		{#each COUNT_VIEWS as option (option.value)}
			<ToggleGroup.Item value={option.value} class="px-2.5 text-xs">
				{option.label}
			</ToggleGroup.Item>
		{/each}
	</ToggleGroup.Root>
	<TrendChart series={shown} label="{label}, {viewLabel.toLowerCase()}" {height} />
</div>
