<script lang="ts">
	import type { Platform, Resource } from '#lib/api/types.ts';
	import type { ResourceRow } from '#lib/data/types.ts';
	import type { ProvenanceNode } from '#lib/data/provenance.ts';
	import { compact, kindLabel, platformColor, platformLabel, whole } from '#lib/format.ts';
	import { withScope } from '#lib/scope.svelte.ts';

	/**
	 * One model or dataset as a card: what it is, who made it, how it's used, and where else it's
	 * published.
	 *
	 * The whole card is one link to the resource's page, with the title as the accessible name; the
	 * "also on" links sit above that layer so they stay separately clickable rather than nesting a
	 * link inside a link.
	 */
	let {
		resource,
		platform,
		row,
		elsewhere
	}: {
		resource: Resource;
		platform: Platform | null;
		row: ResourceRow | undefined;
		elsewhere: ProvenanceNode[];
	} = $props();

	const card = $derived(resource.card ?? null);
	// Patra records 0 when no accuracy was measured; showing "0.0% test accuracy" would read as a
	// score. Only a positive figure is one.
	const hasAccuracy = $derived((card?.accuracy ?? 0) > 0);
	const id = $derived(resource.id!.toLowerCase());

	const facts = $derived(
		[card?.category, card?.framework, card?.modelType, card?.format, card?.license]
			.map((value) => value?.trim())
			.filter(
				(value, i, all): value is string =>
					!!value && all.findIndex((v) => v?.toLowerCase() === value.toLowerCase()) === i
			)
	);

	// Usage figures in the order a reader weighs them, and only the ones this resource reports:
	// a Patra card has deployments, a Hub model downloads and likes.
	// Each label has its singular, so a count of 1 reads "1 like", not "1 likes".
	const usage = $derived(
		[
			{
				key: 'deployments',
				one: 'deployment',
				many: 'deployments',
				value: row?.latest.deployments
			},
			{
				key: 'downloads',
				one: 'download · 30 days',
				many: 'downloads · 30 days',
				value: row?.latest.downloads
			},
			{
				key: 'downloadsAllTime',
				one: 'download all time',
				many: 'downloads all time',
				value: row?.latest.downloadsAllTime
			},
			{ key: 'likes', one: 'like', many: 'likes', value: row?.latest.likes }
		]
			.filter((item): item is typeof item & { value: number } => item.value !== undefined)
			.map((item) => ({
				key: item.key,
				value: item.value,
				label: item.value === 1 ? item.one : item.many
			}))
	);
</script>

<article
	class="group relative flex h-full min-w-0 flex-col gap-3 rounded-xl border bg-card p-4 transition-colors hover:border-ring/60"
>
	<header class="flex items-start justify-between gap-3">
		<div class="min-w-0">
			<!-- Names like Yolo_Object_Detecion__SoftToy have no spaces to break at; let them wrap anywhere
			     rather than widening the card past a phone screen. -->
			<h3 class="leading-snug font-medium [overflow-wrap:anywhere]">
				<a
					href={withScope(`/resources/${id}`, ['range'])}
					class="outline-none after:absolute after:inset-0 after:rounded-xl focus-visible:after:ring-3 focus-visible:after:ring-ring/50"
				>
					{resource.name}
				</a>
			</h3>
			<p class="mt-0.5 flex flex-wrap items-center gap-x-2 text-xs text-muted-foreground">
				<span class="inline-flex items-center gap-1">
					<span
						class="inline-block size-2 rounded-full"
						style="background:{platformColor(platform)}"
						aria-hidden="true"
					></span>
					{platformLabel(platform)}
				</span>
				{#if card?.author}<span>by {card.author}</span>{/if}
				{#if card?.publicationYear}<span>{card.publicationYear}</span>{/if}
			</p>
		</div>
		{#if card?.version}
			<!-- Truncated: some Patra versions are whole checkpoint filenames. -->
			<span
				class="max-w-28 shrink-0 truncate rounded-md bg-muted px-1.5 py-0.5 font-mono text-[11px] text-muted-foreground"
				title={card.version}
			>
				{card.version}
			</span>
		{/if}
	</header>

	{#if card?.description}
		<p class="line-clamp-3 text-sm text-muted-foreground">{card.description}</p>
	{:else}
		<p class="text-sm text-muted-foreground/70 italic">
			{card
				? 'No description in Patra.'
				: `A ${kindLabel(resource.type).toLowerCase()} on ${platformLabel(platform)}.`}
		</p>
	{/if}

	{#if facts.length}
		<ul class="flex flex-wrap gap-1.5" aria-label="Details">
			{#each facts as fact (fact)}
				<li
					class="max-w-full truncate rounded-full border px-2 py-0.5 text-[11px] text-muted-foreground"
					title={fact}
				>
					{fact}
				</li>
			{/each}
		</ul>
	{/if}

	<footer class="mt-auto flex flex-col gap-2 border-t pt-3 text-xs">
		{#if usage.length || hasAccuracy || card?.size}
			<dl class="flex flex-wrap gap-x-4 gap-y-1">
				{#each usage as item (item.key)}
					<div class="flex items-baseline gap-1">
						<dt class="sr-only">{item.label}</dt>
						<dd class="font-semibold text-foreground" title={whole(item.value)}>
							{compact(item.value)}
						</dd>
						<dd class="text-muted-foreground" aria-hidden="true">{item.label}</dd>
					</div>
				{/each}
				{#if hasAccuracy}
					<div class="flex items-baseline gap-1">
						<dt class="sr-only">Test accuracy</dt>
						<dd class="font-semibold text-foreground">
							{((card?.accuracy ?? 0) * 100).toFixed(1)}%
						</dd>
						<dd class="text-muted-foreground" aria-hidden="true">test accuracy</dd>
					</div>
				{/if}
				{#if card?.size}
					<div class="flex items-baseline gap-1">
						<dt class="sr-only">Size</dt>
						<dd class="text-muted-foreground">{card.size}</dd>
					</div>
				{/if}
			</dl>
		{:else}
			<p class="text-muted-foreground">No usage figures collected yet.</p>
		{/if}
		{#if elsewhere.length}
			<p
				class="relative z-10 flex max-h-24 flex-wrap items-center gap-x-3 gap-y-1 overflow-auto text-muted-foreground"
			>
				<span>Also on</span>
				{#each elsewhere as node (node.id)}
					<a
						href={withScope(`/resources/${node.id}`, ['range'])}
						class="inline-flex items-center gap-1 hover:text-foreground hover:underline"
						title={node.name}
					>
						<span
							class="inline-block size-2 rounded-full"
							style="background:{platformColor(node.platform)}"
							aria-hidden="true"
						></span>
						{platformLabel(node.platform)}
					</a>
				{/each}
			</p>
		{/if}
	</footer>
</article>
