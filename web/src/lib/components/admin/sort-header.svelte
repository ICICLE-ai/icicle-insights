<script lang="ts" generics="T">
	import { ArrowDown, ArrowUp, ArrowUpDown } from '@lucide/svelte';
	import type { TableControls } from '#lib/table-controls.svelte.ts';

	/**
	 * A column header that sorts its table when clicked, and flips the order on a second click.
	 *
	 * The button sits inside the `th` so the header keeps its column role, and `aria-sort` tells
	 * a screen reader which column leads.
	 */
	let {
		controls,
		key,
		label,
		align = 'left',
		class: className = ''
	}: {
		controls: TableControls<T>;
		key: string;
		label: string;
		align?: 'left' | 'right';
		class?: string;
	} = $props();

	const direction = $derived(controls.directionOf(key));
</script>

<th
	scope="col"
	class="px-4 py-2 font-medium {align === 'right' ? 'text-right' : 'text-left'} {className}"
	aria-sort={direction === 'asc' ? 'ascending' : direction === 'desc' ? 'descending' : 'none'}
>
	<button
		type="button"
		class="-mx-1 inline-flex items-center gap-1 rounded px-1 hover:text-foreground focus-visible:ring-2 focus-visible:ring-ring/50 focus-visible:outline-none {direction
			? 'text-foreground'
			: ''} {align === 'right' ? 'flex-row-reverse' : ''}"
		onclick={() => controls.toggle(key)}
	>
		{label}
		{#if direction === 'asc'}
			<ArrowUp class="size-3" aria-hidden="true" />
		{:else if direction === 'desc'}
			<ArrowDown class="size-3" aria-hidden="true" />
		{:else}
			<ArrowUpDown class="size-3 opacity-40" aria-hidden="true" />
		{/if}
	</button>
</th>
