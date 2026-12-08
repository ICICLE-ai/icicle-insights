<script lang="ts">
	import type { Point } from '#lib/data/types.ts';

	/**
	 * A trend at a glance: one thin line in its platform's colour over a fading wash, with the
	 * newest value marked.
	 *
	 * No axes and no tooltip — a sparkline answers "up, down or flat" beside a number that already
	 * states the value. Anything more precise belongs in the main chart or its table view.
	 *
	 * `color` is the platform's series colour, so a tile's line matches the dot beside its name.
	 * Without one the line stays in the de-emphasis ink.
	 */
	let {
		points,
		width = 120,
		height = 28,
		label,
		color = 'var(--muted-foreground)'
	}: {
		points: readonly Point[];
		width?: number;
		height?: number;
		label: string;
		color?: string;
	} = $props();

	// Each sparkline defines its own gradient, and ids are page-global.
	const uid = $props.id();
	const gradient = `spark-${uid}`;

	const PAD = 3;

	const path = $derived.by(() => {
		if (points.length < 2) return null;
		const values = points.map((p) => p.v);
		const min = Math.min(...values);
		const max = Math.max(...values);
		const span = max - min || 1;
		const coords = points.map((p, i) => [
			PAD + (i / (points.length - 1)) * (width - PAD * 2),
			// A flat series sits mid-height rather than on the floor, so "no change" reads as level.
			max === min ? height / 2 : height - PAD - ((p.v - min) / span) * (height - PAD * 2)
		]);
		const line = coords
			.map(([x, y], i) => `${i ? 'L' : 'M'}${x.toFixed(1)},${y.toFixed(1)}`)
			.join('');
		const first = coords[0];
		const last = coords[coords.length - 1];
		return {
			d: line,
			area: `${line}L${last[0].toFixed(1)},${height}L${first[0].toFixed(1)},${height}Z`,
			end: last
		};
	});
</script>

{#if path}
	<svg
		{width}
		{height}
		viewBox="0 0 {width} {height}"
		role="img"
		aria-label={label}
		class="block max-w-full overflow-visible"
	>
		<defs>
			<linearGradient id={gradient} x1="0" y1="0" x2="0" y2="1">
				<stop offset="0%" stop-color={color} stop-opacity="0.28" />
				<stop offset="100%" stop-color={color} stop-opacity="0" />
			</linearGradient>
		</defs>
		<path d={path.area} fill="url(#{gradient})" stroke="none" />
		<path
			d={path.d}
			fill="none"
			stroke={color}
			stroke-width="1.5"
			stroke-linejoin="round"
			stroke-linecap="round"
		/>
		<circle
			cx={path.end[0]}
			cy={path.end[1]}
			r="2.5"
			fill={color}
			stroke="var(--card)"
			stroke-width="1.5"
		/>
	</svg>
{:else}
	<div class="max-w-full" style="width:{width}px;height:{height}px" aria-hidden="true"></div>
{/if}
