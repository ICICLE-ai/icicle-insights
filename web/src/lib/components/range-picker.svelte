<script lang="ts">
	import * as ToggleGroup from '#lib/components/ui/toggle-group/index.ts';
	import { RANGES, rangeID, setParams } from '#lib/scope.svelte.ts';

	/** The date range, first in the filter row because it is the filter everyone reaches for. */
</script>

<ToggleGroup.Root
	type="single"
	variant="outline"
	size="sm"
	value={rangeID()}
	onValueChange={(value) => value && setParams({ range: value })}
	aria-label="Date range"
>
	{#each RANGES as range (range.id)}
		<ToggleGroup.Item value={range.id} aria-label={range.label} class="px-2.5 text-xs">
			{range.short}
		</ToggleGroup.Item>
	{/each}
</ToggleGroup.Root>
