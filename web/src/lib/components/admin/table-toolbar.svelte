<script lang="ts" generics="T">
	import { Search, X } from '@lucide/svelte';
	import type { Snippet } from 'svelte';
	import { Button } from '#lib/components/ui/button/index.ts';
	import { Input } from '#lib/components/ui/input/index.ts';
	import * as Select from '#lib/components/ui/select/index.ts';
	import type { TableControls } from '#lib/table-controls.svelte.ts';

	/**
	 * The search box and filter dropdowns above an admin table.
	 *
	 * The count beside them says how many rows are showing, so a search that hides most of the
	 * table is never mistaken for an empty one.
	 */
	let {
		controls,
		label,
		placeholder,
		shown,
		total,
		children
	}: {
		controls: TableControls<T>;
		/** What the table holds, for the search box's accessible name, such as "resources". */
		label: string;
		placeholder: string;
		shown: number;
		total: number;
		/** Extra controls, placed after the filters. */
		children?: Snippet;
	} = $props();
</script>

<div class="flex flex-wrap items-center gap-2" role="search" aria-label="Search {label}">
	<div class="relative w-full max-w-72">
		<Search
			class="pointer-events-none absolute top-1/2 left-2.5 size-3.5 -translate-y-1/2 text-muted-foreground"
		/>
		<Input
			bind:value={controls.query}
			{placeholder}
			aria-label="Search {label}"
			type="search"
			class="h-8 pl-8"
		/>
	</div>
	{#each controls.options.filters ?? [] as filter (filter.key)}
		{@const chosen = controls.filters[filter.key] ?? ''}
		<!-- A chosen value whose option has gone, such as a deleted resource, still shows, so the
		     table never reads "All" while it is narrowed. -->
		{@const shownLabel = chosen
			? (filter.options.find((o) => o.value === chosen)?.label ?? chosen)
			: filter.allLabel}
		<Select.Root
			type="single"
			value={chosen}
			onValueChange={(value) => controls.setFilter(filter.key, value)}
		>
			<Select.Trigger class="w-44" aria-label="{filter.label}: {shownLabel}">
				{shownLabel}
			</Select.Trigger>
			<Select.Content>
				<Select.Item value="" label={filter.allLabel} />
				{#each filter.options as option (option.value)}
					<Select.Item value={option.value} label={option.label} />
				{/each}
			</Select.Content>
		</Select.Root>
	{/each}
	{@render children?.()}
	{#if controls.narrowed}
		<Button variant="ghost" size="sm" onclick={() => controls.clear()}>
			<X /> Clear
		</Button>
	{/if}
	<p class="ml-auto text-xs text-muted-foreground" aria-live="polite">
		{shown === total ? `${total} ${total === 1 ? 'row' : 'rows'}` : `${shown} of ${total}`}
	</p>
</div>
