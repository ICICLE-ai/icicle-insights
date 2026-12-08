<script lang="ts">
	import { api } from '#lib/api/client.ts';
	import type { LoginGroup, LoginGrouping, LoginSeries, LoginSourceKind } from '#lib/api/types.ts';
	import * as Card from '#lib/components/ui/card/index.ts';
	import * as ToggleGroup from '#lib/components/ui/toggle-group/index.ts';
	import CountChart from '#lib/components/count-chart.svelte';
	import type { TrendSeries } from '#lib/components/trend-chart.svelte';
	import { whole } from '#lib/format.ts';
	import { query } from '#lib/query.svelte.ts';

	/**
	 * Daily portal sign-ins for one service resource, split by how people signed in.
	 *
	 * By kind the three lines are TACC accounts, institutions and Globus ID. By source the five
	 * largest named sources get a line each and the rest share one. The server has
	 * already folded any source with fewer than five people that day into *Other*, so no name here
	 * can point at one person.
	 *
	 * Google, GitHub and ORCID sign-ins are left out by the server, as they are on Usage: those
	 * options are going away and name no institution. Leaving them out there keeps them out of
	 * *Other* as well.
	 */
	let {
		resourceID,
		resourceName,
		from,
		to,
		rangeText,
		hideWhenEmpty = false
	}: {
		/** One resource, or every resource that reports sign-ins, which is only the portal's. */
		resourceID?: string;
		resourceName: string;
		from: string;
		to: string;
		rangeText: string;
		/** Render nothing until Tapis has reported a day, rather than an empty card. */
		hideWhenEmpty?: boolean;
	} = $props();

	let groupBy = $state<LoginGrouping>('kind');

	const KIND_LABELS: Record<LoginSourceKind, string> = {
		tacc: 'TACC',
		institution: 'Institution',
		globus_id: 'Globus ID',
		// The server leaves these out; the label only keeps the record complete.
		social: 'Google, GitHub or ORCID'
	};
	const KIND_ORDER: LoginSourceKind[] = ['tacc', 'institution', 'globus_id'];
	const NAMED_LINES = 5;

	const data = query(() =>
		api<LoginSeries>('/insights/logins', { query: { from, to, resourceID, groupBy } })
	);

	const label = (group: LoginGroup) =>
		group.key === 'other'
			? 'Other'
			: groupBy === 'kind' && group.kind
				? KIND_LABELS[group.kind]
				: group.name;

	const groups = $derived(data.data?.groups ?? []);

	/** Groups as chart lines: kinds in a fixed order, sources largest first with a shared tail. */
	const lines = $derived.by((): TrendSeries[] => {
		const toLine = (group: LoginGroup, color: string): TrendSeries => ({
			key: group.key,
			label: label(group),
			color,
			points: group.points.map((p) => ({ t: p.t, v: p.logins }))
		});

		if (groupBy === 'kind') {
			return KIND_ORDER.flatMap((kind, i) => {
				const group = groups.find((g) => g.kind === kind);
				return group ? [toLine(group, `var(--series-${i + 1})`)] : [];
			});
		}

		const named = groups.filter((g) => g.key !== 'other');
		const shown = named.slice(0, NAMED_LINES);
		const rest = [...named.slice(NAMED_LINES), ...groups.filter((g) => g.key === 'other')];
		const result = shown.map((group, i) => toLine(group, `var(--series-${i + 1})`));
		if (rest.length) {
			const days = data.data?.reportedDays ?? [];
			result.push({
				key: 'rest',
				label: named.length > NAMED_LINES ? 'Everything else' : 'Other',
				color: 'var(--muted-foreground)',
				points: days.map((t, i) => ({
					t,
					v: rest.reduce((sum, group) => sum + (group.points[i]?.logins ?? 0), 0)
				}))
			});
		}
		return result;
	});

	const total = $derived(groups.reduce((sum, g) => sum + g.logins, 0));
	const reported = $derived(data.data?.reportedDays.length ?? 0);
</script>

{#if !hideWhenEmpty || reported}
	<Card.Root class={data.loading ? 'opacity-60 transition-opacity' : 'transition-opacity'}>
		<Card.Header class="gap-3">
			<div class="flex flex-wrap items-start justify-between gap-3">
				<div>
					<Card.Title class="text-sm">Sign-ins</Card.Title>
					<Card.Description class="text-xs">
						{#if reported}
							{whole(total)} sign-ins over {whole(reported)} reported days in the last {rangeText}
						{:else}
							How people sign in to {resourceName}
						{/if}
					</Card.Description>
				</div>
				<ToggleGroup.Root
					type="single"
					variant="outline"
					size="sm"
					value={groupBy}
					onValueChange={(value) => value && (groupBy = value as LoginGrouping)}
					aria-label="Split sign-ins by"
				>
					<ToggleGroup.Item value="kind" class="px-2.5 text-xs">By kind</ToggleGroup.Item>
					<ToggleGroup.Item value="source" class="px-2.5 text-xs">By source</ToggleGroup.Item>
				</ToggleGroup.Root>
			</div>
		</Card.Header>
		<Card.Content>
			{#if data.error && !data.data}
				<p class="text-sm text-muted-foreground">Sign-ins could not be loaded.</p>
			{:else if data.data && reported === 0}
				<p class="text-sm text-muted-foreground">
					No sign-in counts have been reported for this range.
				</p>
			{:else}
				<CountChart
					height={240}
					label="Sign-ins to {resourceName} by {groupBy}, last {rangeText}"
					series={lines}
				/>
				{#if groupBy === 'source'}
					<p class="mt-3 text-xs text-muted-foreground">
						A source with fewer than five people on a day is counted under Other for that day.
					</p>
				{/if}
			{/if}
		</Card.Content>
	</Card.Root>
{/if}
