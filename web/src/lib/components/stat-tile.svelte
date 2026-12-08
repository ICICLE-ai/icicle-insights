<script lang="ts">
	import Delta from './delta.svelte';
	import PlatformDot from './platform-dot.svelte';
	import Sparkline from './sparkline.svelte';
	import type { Tile } from '#lib/data/types.ts';
	import {
		compact,
		platformColor,
		metricDescription,
		metricLabel,
		metricPeriod,
		metricPlatform,
		metricShort,
		whole
	} from '#lib/format.ts';

	/**
	 * One metric's standing: the value, its change over the range, and a sparkline.
	 *
	 * A button when `onselect` is given, because on the overview a tile is also how you choose what
	 * the main chart plots — and a control has to be reachable from the keyboard like one.
	 *
	 * `showPlatform` names the platform a single-platform metric comes from. The overview sets it
	 * under "All platforms", where a bare "Likes" next to "Stars" was read as GitHub likes; with one
	 * platform chosen the header already says which.
	 *
	 * The name stays short and the period it covers sits under the value, so "Downloads" fits on a
	 * phone and nobody reads a 14-day window as a running total. A total's change is written as a
	 * count: on small numbers "+222%" made a few new stars look dramatic. A window's change stays a
	 * percentage, because its absolute number is already the activity.
	 */
	let {
		tile,
		selected = false,
		showPlatform = false,
		onselect
	}: { tile: Tile; selected?: boolean; showPlatform?: boolean; onselect?: () => void } = $props();

	const label = $derived(metricLabel(tile.type));
	const short = $derived(metricShort(tile.type));
	const period = $derived(metricPeriod(tile.type));
	const description = $derived(metricDescription(tile.type));
	const platform = $derived(showPlatform ? metricPlatform(tile.type) : undefined);
	// The line takes its platform's colour even when the name is not shown: a metric has one source.
	const color = $derived(platformColor(metricPlatform(tile.type)));
</script>

{#snippet body()}
	<span class="flex min-w-0 items-baseline justify-between gap-2 text-xs text-muted-foreground">
		<!-- The metric keeps its name; on a narrow tile the platform's name gives way instead,
			since its coloured dot still says which. -->
		<span class="shrink-0" title={description}>{short}</span>
		{#if platform}
			<span class="block min-w-0 overflow-hidden text-[11px]"><PlatformDot {platform} /></span>
		{/if}
	</span>
	<span class="flex flex-wrap items-baseline gap-x-2">
		<span class="text-2xl font-semibold tracking-tight" title={whole(tile.current)}>
			{compact(tile.current)}
		</span>
		<Delta
			current={tile.current}
			start={tile.atStart}
			mode={tile.kind === 'window' ? 'percent' : 'absolute'}
		/>
	</span>
	<span class="text-[11px] text-muted-foreground">{period}</span>
	{#if tile.series.length > 1}
		<Sparkline points={tile.series} width={140} height={26} label="{label} trend" {color} />
	{:else if tile.kind === 'lifetime'}
		<span class="text-[11px] leading-[26px] text-muted-foreground">Lifetime total</span>
	{:else}
		<span class="text-[11px] leading-[26px] text-muted-foreground">One reading so far</span>
	{/if}
{/snippet}

{#if onselect}
	<button
		type="button"
		onclick={onselect}
		aria-pressed={selected}
		class="flex min-w-0 cursor-pointer flex-col gap-1 rounded-xl border bg-card p-3 text-left transition-colors outline-none hover:border-ring/60 focus-visible:ring-3 focus-visible:ring-ring/50
			{selected ? 'border-foreground/60 ring-2 ring-foreground/10' : ''}"
	>
		{@render body()}
	</button>
{:else}
	<div class="flex min-w-0 flex-col gap-1 rounded-xl border bg-card p-3">
		{@render body()}
	</div>
{/if}
