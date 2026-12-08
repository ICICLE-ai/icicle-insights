<script lang="ts">
	import TableViewport from '#lib/components/table-viewport.svelte';
	import * as Card from '#lib/components/ui/card/index.ts';
	import * as Select from '#lib/components/ui/select/index.ts';
	import * as ToggleGroup from '#lib/components/ui/toggle-group/index.ts';
	import { Skeleton } from '#lib/components/ui/skeleton/index.ts';
	import LoadError from '#lib/components/load-error.svelte';
	import { api } from '#lib/api/client.ts';
	import type { VisitOrganizationBreakdown } from '#lib/api/types.ts';
	import { whole } from '#lib/format.ts';
	import { visitKindLabel } from '#lib/organizations.ts';
	import { query } from '#lib/query.svelte.ts';
	import { rangeLabel, scope } from '#lib/scope.svelte.ts';

	/**
	 * Which organizations open and use the portal's services, from signed-in visits only.
	 *
	 * A visit keeps just the email domain of the visitor's account, so organizations are as good as
	 * the names an administrator has given those domains. For anyone but an administrator the
	 * server merges small organizations, because a count of one from a small company is nearly a
	 * name. This component shows whatever the server returned and says when merging happened.
	 */
	let { services }: { services: { portalID: string; name: string }[] } = $props();

	const ALL = '';
	let service = $state(ALL);
	type Measure = 'opened' | 'used';
	let measure = $state<Measure>('opened');

	const data = query(() => {
		const { from, to } = scope();
		return api<VisitOrganizationBreakdown>('/insights/visits/organizations', {
			query: { from, to, service: service || undefined }
		});
	});

	const serviceName = $derived(services.find((s) => s.portalID === service)?.name);
	const rows = $derived(
		(data.data?.organizations ?? [])
			.filter((o) => o[measure] > 0)
			.toSorted((a, b) =>
				a.kind === 'grouped' ? 1 : b.kind === 'grouped' ? -1 : b[measure] - a[measure]
			)
	);
	const kinds = $derived(
		(data.data?.kinds ?? [])
			.filter((k) => k[measure] > 0)
			.toSorted((a, b) => b[measure] - a[measure])
	);
	const largest = $derived(Math.max(1, ...kinds.map((k) => k[measure])));
</script>

<Card.Root class={data.loading ? 'opacity-60 transition-opacity' : 'transition-opacity'}>
	<Card.Header class="gap-3">
		<div class="flex flex-wrap items-start justify-between gap-3">
			<div>
				<Card.Title class="text-sm">Organizations</Card.Title>
				<Card.Description class="text-xs">
					Signed-in visitors by the organization of their account, last {rangeLabel()}.
				</Card.Description>
			</div>
			<div class="flex flex-wrap gap-2">
				<Select.Root type="single" bind:value={service}>
					<Select.Trigger size="sm" class="min-w-40 text-xs" aria-label="Service">
						{serviceName ?? 'All services'}
					</Select.Trigger>
					<Select.Content>
						<Select.Item value={ALL} label="All services" />
						{#each services as s (s.portalID)}<Select.Item
								value={s.portalID}
								label={s.name}
							/>{/each}
					</Select.Content>
				</Select.Root>
				<ToggleGroup.Root
					type="single"
					variant="outline"
					size="sm"
					value={measure}
					onValueChange={(value) => value && (measure = value as Measure)}
					aria-label="Measure"
				>
					<ToggleGroup.Item value="opened" class="px-2.5 text-xs">Opened</ToggleGroup.Item>
					<ToggleGroup.Item value="used" class="px-2.5 text-xs">Used</ToggleGroup.Item>
				</ToggleGroup.Root>
			</div>
		</div>
	</Card.Header>
	<Card.Content class="flex flex-col gap-5">
		{#if data.error && !data.data}
			<LoadError error={data.error} retry={data.refresh} />
		{:else if !data.data}
			<Skeleton class="h-40 rounded-xl" />
		{:else if rows.length === 0}
			<p class="py-6 text-center text-sm text-muted-foreground">
				No signed-in visits in this range.
			</p>
		{:else}
			<section aria-label="By type" class="flex flex-col gap-1.5">
				<h3 class="text-xs font-medium text-muted-foreground">By type</h3>
				{#each kinds as k (k.kind)}
					<div class="grid grid-cols-[9rem_1fr_3.5rem] items-center gap-3 text-xs">
						<span>{visitKindLabel(k.kind)}</span>
						<span class="h-2 rounded-full bg-muted">
							<span
								class="block h-2 rounded-full bg-linear-to-r from-aggregate/60 to-aggregate"
								style="width: {(k[measure] / largest) * 100}%"
							></span>
						</span>
						<span class="text-right tabular-nums">{whole(k[measure])}</span>
					</div>
				{/each}
			</section>

			<TableViewport label="Visits by organization" class="rounded-xl border">
				<table class="numeric w-full min-w-[560px] text-sm">
					<caption class="sr-only">Visits by organization, last {rangeLabel()}</caption>
					<thead class="bg-muted text-xs text-muted-foreground">
						<tr>
							<th scope="col" class="px-4 py-2 text-left font-medium">Organization</th>
							<th scope="col" class="px-4 py-2 text-left font-medium">Type</th>
							<th scope="col" class="px-4 py-2 text-right font-medium">Opened</th>
							<th scope="col" class="px-4 py-2 text-right font-medium">Used</th>
							{#if !service}
								<th scope="col" class="px-4 py-2 text-left font-medium">Top services</th>
							{/if}
						</tr>
					</thead>
					<tbody>
						{#each rows as o (o.key)}
							<tr class="border-t">
								<th scope="row" class="px-4 py-2 text-left font-medium">
									{o.name}
									{#if o.name !== o.key && o.key.includes('.')}
										<span class="ml-1 font-mono text-xs font-normal text-muted-foreground">
											{o.key}
										</span>
									{/if}
								</th>
								<td class="px-4 py-2 text-muted-foreground">{visitKindLabel(o.kind)}</td>
								<td class="px-4 py-2 text-right">{whole(o.opened)}</td>
								<td class="px-4 py-2 text-right">{whole(o.used)}</td>
								{#if !service}
									<td class="px-4 py-2 text-xs text-muted-foreground">
										{o.services
											.filter((s) => s[measure] > 0)
											.slice(0, 3)
											.map((s) => `${s.name} ${whole(s[measure])}`)
											.join(' · ')}
									</td>
								{/if}
							</tr>
						{/each}
					</tbody>
				</table>
			</TableViewport>
		{/if}
		<p class="text-xs text-muted-foreground">
			Counted in user-days from the email domain of each account; nothing else about a visitor is
			kept. Accounts TACC issues, which have no institutional email, count under TACC.
			{#if data.data?.grouped}
				Days when fewer than {data.data.minimumPublicCount} people from an organization opened or used
				a service count under Other organizations, so no one can be singled out.
			{/if}
		</p>
	</Card.Content>
</Card.Root>
