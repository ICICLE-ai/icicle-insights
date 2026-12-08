<script lang="ts">
	import TableViewport from '#lib/components/table-viewport.svelte';
	import * as Card from '#lib/components/ui/card/index.ts';
	import * as ToggleGroup from '#lib/components/ui/toggle-group/index.ts';
	import { Skeleton } from '#lib/components/ui/skeleton/index.ts';
	import CountChart from '#lib/components/count-chart.svelte';
	import OrganizationBreakdown from '#lib/components/organization-breakdown.svelte';
	import LoginSourcesCard from '#lib/components/login-sources-card.svelte';
	import LoadError from '#lib/components/load-error.svelte';
	import type { TrendSeries } from '#lib/components/trend-chart.svelte';
	import { api } from '#lib/api/client.ts';
	import type { VisitCounts, VisitSeries } from '#lib/api/types.ts';
	import { Button } from '#lib/components/ui/button/index.ts';
	import { Download } from '@lucide/svelte';
	import { downloadCsv } from '#lib/csv.ts';
	import { whole } from '#lib/format.ts';
	import { query } from '#lib/query.svelte.ts';
	import { rangeLabel, scope } from '#lib/scope.svelte.ts';

	/**
	 * Which ICICLE services people open and use from the portal.
	 *
	 * Signed-in figures lead and are the only ones totalled: each is a verified Tapis user, counted
	 * once per service a day. Signed-out visits to the public pages are shown on request, apart,
	 * because anyone with enough addresses can inflate them.
	 */
	const data = query(() => {
		const { from, to } = scope();
		return api<VisitSeries>('/insights/visits', { query: { from, to } });
	});

	type Measure = 'opened' | 'used';
	type Audience = 'signedIn' | 'anonymous';
	let measure = $state<Measure>('opened');
	let audience = $state<Audience>('signedIn');

	const LINES = 6;
	const field = $derived(
		`${measure}${audience === 'signedIn' ? 'SignedIn' : 'Anonymous'}` as keyof VisitCounts
	);

	const services = $derived(
		(data.data?.services ?? [])
			.filter((s) => audience === 'signedIn' || s.isPublic)
			.toSorted((a, b) => b.totals[field] - a.totals[field])
	);

	/** The largest services get a line each; the rest share one, so the legend stays readable. */
	const lines = $derived.by((): TrendSeries[] => {
		const shown = services.slice(0, LINES).filter((s) => s.totals[field] > 0);
		const rest = services.filter((s) => !shown.includes(s));
		const result = shown.map((s, i) => ({
			key: s.portalID,
			label: s.name,
			color: `var(--series-${i + 1})`,
			points: s.points.map((p) => ({ t: p.t, v: p.counts[field] }))
		}));
		const restPoints = new Map<string, number>();
		for (const s of rest) {
			for (const p of s.points) restPoints.set(p.t, (restPoints.get(p.t) ?? 0) + p.counts[field]);
		}
		if ([...restPoints.values()].some((v) => v > 0)) {
			result.push({
				key: 'rest',
				label: 'Everything else',
				color: 'var(--muted-foreground)',
				points: [...restPoints].sort(([a], [b]) => a.localeCompare(b)).map(([t, v]) => ({ t, v }))
			});
		}
		return result;
	});

	const total = $derived(services.reduce((sum, s) => sum + s.totals[field], 0));

	/**
	 * Uses per open, signed in, as a whole percentage. Blank for a service that has never posted
	 * `used`: most only report opens, and 0% would read as nobody using them.
	 */
	// Opens and uses are counted apart, so a service that posts a use without an open could pass
	// 100%. A share of opens cannot, so it stops there.
	const usedPerOpen = (t: VisitCounts): number | null =>
		t.usedSignedIn > 0 && t.openedSignedIn > 0
			? Math.min(100, Math.round((t.usedSignedIn / t.openedSignedIn) * 100))
			: null;

	function exportCsv() {
		const { from, to } = scope();
		downloadCsv(
			`icicle-usage-${from}-to-${to}.csv`,
			[
				'Service',
				'Portal id',
				'Public',
				'Opened, signed in',
				'Used, signed in',
				'Used per open (%)',
				'Opened, signed out',
				'Used, signed out'
			],
			(data.data?.services ?? []).map((s) => [
				s.name,
				s.portalID,
				s.isPublic ? 'yes' : 'no',
				s.totals.openedSignedIn,
				s.totals.usedSignedIn,
				usedPerOpen(s.totals),
				s.isPublic ? s.totals.openedAnonymous : null,
				s.isPublic ? s.totals.usedAnonymous : null
			])
		);
	}
	const noun = $derived(audience === 'signedIn' ? 'user-days' : 'address-days');
</script>

<svelte:head><title>Usage · ICICLE Insights</title></svelte:head>

<div class="flex flex-col gap-6">
	<div>
		<h1 class="text-xl font-semibold tracking-tight">Usage</h1>
		<p class="text-sm text-muted-foreground">
			Which ICICLE services people open and use from the portal.
		</p>
	</div>

	{#if data.error && !data.data}
		<LoadError error={data.error} retry={data.refresh} />
	{:else if !data.data}
		<Skeleton class="h-[420px] rounded-xl" />
	{:else if data.data.services.length === 0}
		<div class="rounded-xl border bg-card p-8 text-center text-sm text-muted-foreground">
			Usage appears here once an administrator lists the portal's services.
		</div>
	{:else}
		<Card.Root class={data.loading ? 'opacity-60 transition-opacity' : 'transition-opacity'}>
			<Card.Header class="gap-3">
				<div class="flex flex-wrap items-start justify-between gap-3">
					<div>
						<Card.Title class="text-sm">
							{measure === 'opened' ? 'Services opened' : 'Services used'}
						</Card.Title>
						<Card.Description class="text-xs">
							{whole(total)}
							{noun} in the last {rangeLabel()}. Each visitor counts once per service a day.
						</Card.Description>
					</div>
					<div class="flex flex-wrap gap-2">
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
						<ToggleGroup.Root
							type="single"
							variant="outline"
							size="sm"
							value={audience}
							onValueChange={(value) => value && (audience = value as Audience)}
							aria-label="Visitors"
						>
							<ToggleGroup.Item value="signedIn" class="px-2.5 text-xs">Signed in</ToggleGroup.Item>
							<ToggleGroup.Item value="anonymous" class="px-2.5 text-xs">
								Signed out
							</ToggleGroup.Item>
						</ToggleGroup.Root>
					</div>
				</div>
			</Card.Header>
			<Card.Content>
				{#if lines.length}
					<CountChart
						series={lines}
						label="{measure === 'opened' ? 'Services opened' : 'Services used'} by {audience ===
						'signedIn'
							? 'signed-in users'
							: 'signed-out visitors'}, last {rangeLabel()}"
					/>
				{:else}
					<p class="py-10 text-center text-sm text-muted-foreground">No visits in this range.</p>
				{/if}
				{#if audience === 'anonymous'}
					<p class="mt-3 text-xs text-muted-foreground">
						Signed-out visits are counted only for public pages, once per network address a day.
						They are not verified, so they are never added to the signed-in figures.
					</p>
				{/if}
			</Card.Content>
		</Card.Root>

		<div class="-mb-3 flex justify-end">
			<Button variant="outline" size="sm" onclick={exportCsv}>
				<Download />
				Download CSV
			</Button>
		</div>
		<TableViewport label="Visits by service" class="rounded-xl bg-card">
			<table class="numeric w-full min-w-[720px] text-sm">
				<caption class="sr-only">Visits by service, last {rangeLabel()}</caption>
				<thead class="bg-muted text-xs text-muted-foreground">
					<tr>
						<th scope="col" class="px-4 py-2 text-left font-medium">Service</th>
						<th scope="col" class="px-4 py-2 text-right font-medium">Opened, signed in</th>
						<th scope="col" class="px-4 py-2 text-right font-medium">Used, signed in</th>
						<th
							scope="col"
							class="px-4 py-2 text-right font-medium"
							title="Of the people who opened it signed in, the share who also used it"
						>
							Used per open
						</th>
						<th scope="col" class="px-4 py-2 text-right font-medium">Opened, signed out</th>
						<th scope="col" class="px-4 py-2 text-right font-medium">Used, signed out</th>
					</tr>
				</thead>
				<tbody>
					{#each data.data.services as s (s.portalID)}
						<tr class="border-t">
							<th scope="row" class="px-4 py-2 text-left font-medium">
								{s.name}
								{#if s.isPublic}<span class="ml-1 text-xs font-normal text-muted-foreground">
										public
									</span>{/if}
							</th>
							<td class="px-4 py-2 text-right">{whole(s.totals.openedSignedIn)}</td>
							<td class="px-4 py-2 text-right">{whole(s.totals.usedSignedIn)}</td>
							<td class="px-4 py-2 text-right">
								{usedPerOpen(s.totals) === null ? '—' : `${usedPerOpen(s.totals)}%`}
							</td>
							<td class="px-4 py-2 text-right text-muted-foreground">
								{s.isPublic ? whole(s.totals.openedAnonymous) : '—'}
							</td>
							<td class="px-4 py-2 text-right text-muted-foreground">
								{s.isPublic ? whole(s.totals.usedAnonymous) : '—'}
							</td>
						</tr>
					{/each}
				</tbody>
			</table>
		</TableViewport>

		<OrganizationBreakdown services={data.data.services} />
	{/if}

	<!-- Who signs in, beside what they open and use. Only the portal's resource takes sign-ins
		(LOGIN_RESOURCE_ID), so the series across every resource is the portal's. Hidden until
		Tapis reports its first day. -->
	<LoginSourcesCard
		resourceName="the portal"
		from={scope().from}
		to={scope().to}
		rangeText={rangeLabel()}
		hideWhenEmpty
	/>
</div>
