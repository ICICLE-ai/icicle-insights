<script lang="ts">
	import TableViewport from '#lib/components/table-viewport.svelte';
	import { toast } from 'svelte-sonner';
	import ConfirmAction from '#lib/components/admin/confirm-action.svelte';
	import { CircleAlert, CircleCheck, TriangleAlert, RefreshCw } from '@lucide/svelte';
	import * as Card from '#lib/components/ui/card/index.ts';
	import { Button } from '#lib/components/ui/button/index.ts';
	import { Skeleton } from '#lib/components/ui/skeleton/index.ts';
	import LoadError from '#lib/components/load-error.svelte';
	import { adminApi } from '#lib/admin/api.ts';
	import type { Resource, ServiceToken, Vault } from '#lib/api/types.ts';
	import { formatDate, formatRelative, metricLabel, whole } from '#lib/format.ts';
	import { query } from '#lib/query.svelte.ts';

	/**
	 * Is collection healthy? The queue and the scheduler's heartbeat say whether work is flowing;
	 * the failure log says what broke; watermarks say how far each rolling metric has been counted.
	 *
	 * Status always pairs its colour with an icon and a word, so it never rests on colour alone.
	 */
	const data = query(async () => {
		const [queue, failures, watermarks, vaults, tokens, resources] = await Promise.all([
			adminApi.queues(),
			adminApi.failures(50),
			adminApi.watermarks(),
			adminApi.vaults(),
			adminApi.serviceTokens(),
			adminApi.resources()
		]);
		return {
			queue,
			failures,
			watermarks,
			expiring: expiringCredentials(vaults, tokens, resources)
		};
	});

	/** How far ahead a credential's expiry is worth a warning. Matches the Vaults page. */
	const SOON = 14 * 86_400_000;

	interface Expiring {
		key: string;
		kind: 'Platform token' | 'Service token';
		name: string;
		expiresAt: string;
		expired: boolean;
		href: string;
	}

	/**
	 * Credentials that have expired or will within two weeks, soonest first.
	 *
	 * Shown here because an expired platform token stops collection without any other sign, and
	 * every missed day of a 14-day traffic window is lost for good. Only the newest unrevoked
	 * service token per service counts: issuing a new one revokes the old, so an old one expiring
	 * is not news.
	 */
	function expiringCredentials(
		vaults: Vault[],
		tokens: ServiceToken[],
		resources: Resource[]
	): Expiring[] {
		const now = Date.now();
		const due = (at: string | null | undefined) => !!at && Date.parse(at) - now < SOON;
		const newest = new Map<string, ServiceToken>();
		for (const token of tokens) {
			if (token.revokedAt) continue;
			// The sign-ins token belongs to no resource; it is one credential of its own.
			const key = token.resourceID?.toLowerCase() ?? (token.purpose === 'logins' ? 'sign-ins' : '');
			if (!key) continue;
			const held = newest.get(key);
			if (!held || Date.parse(token.createdAt ?? '') > Date.parse(held.createdAt ?? ''))
				newest.set(key, token);
		}
		const serviceName = (id: string) =>
			id === 'sign-ins'
				? 'Sign-ins'
				: (resources.find((r) => r.id?.toLowerCase() === id)?.name ?? 'Unknown service');
		return [
			...vaults
				.filter((v) => due(v.expiresAt))
				.map((v) => ({
					key: `vault-${v.id}`,
					kind: 'Platform token' as const,
					name: v.name ?? '—',
					expiresAt: v.expiresAt!,
					expired: Date.parse(v.expiresAt!) < now,
					href: '/admin/vaults'
				})),
			...[...newest]
				.filter(([, t]) => due(t.expiresAt))
				.map(([id, t]) => ({
					key: `token-${t.id}`,
					kind: 'Service token' as const,
					name: `${serviceName(id)}${t.label ? ` · ${t.label}` : ''}`,
					expiresAt: t.expiresAt!,
					expired: Date.parse(t.expiresAt!) < now,
					href: '/admin/service-tokens'
				}))
		].sort((a, b) => Date.parse(a.expiresAt) - Date.parse(b.expiresAt));
	}

	// The four states `AdminInsightController` reports. "Not observed" is not a fault on a fresh
	// deployment — the heartbeat is written by the scheduler's first run — so it reads as a warning.
	const SCHEDULER: Record<string, { label: string; tone: 'good' | 'warn' | 'bad' }> = {
		healthy: { label: 'Healthy', tone: 'good' },
		stale: { label: 'Stale — no recent heartbeat', tone: 'bad' },
		notObserved: { label: 'Not seen yet', tone: 'warn' },
		unavailable: { label: 'Valkey unreachable', tone: 'bad' }
	};
	const scheduler = $derived(
		SCHEDULER[data.data?.queue.schedulerState ?? ''] ?? {
			label: data.data?.queue.schedulerState ?? '',
			tone: 'warn'
		}
	);
	let expanded = $state<string | null>(null);
	let clearing = $state(false);
	let dismissing = $state<string | null>(null);

	async function dismissFailure(id: string) {
		dismissing = id;
		try {
			await adminApi.dismissFailure(id);
			if (expanded === id) expanded = null;
			toast.success('Failure dismissed');
			data.refresh();
		} catch (error) {
			toast.error(error instanceof Error ? error.message : 'Could not dismiss failure.');
		} finally {
			dismissing = null;
		}
	}
</script>

<div class="flex flex-col gap-6">
	<div class="flex items-end justify-between gap-2">
		<div>
			<h1 class="text-xl font-semibold tracking-tight">Operations</h1>
			<p class="text-sm text-muted-foreground">
				Queue health, recent failures and collection progress.
			</p>
		</div>
		<Button variant="outline" size="sm" onclick={data.refresh} disabled={data.loading}>
			<RefreshCw class={data.loading ? 'animate-spin' : ''} /> Refresh
		</Button>
	</div>

	{#if data.error && !data.data}
		<LoadError error={data.error} retry={data.refresh} />
	{:else if !data.data}
		<Skeleton class="h-28 rounded-xl" />
		<Skeleton class="h-64 rounded-xl" />
	{:else}
		{@const { queue, failures, watermarks, expiring } = data.data}
		<section class="grid gap-3 sm:grid-cols-3" aria-label="Queue">
			<div class="flex flex-col gap-1 rounded-xl border bg-card p-4">
				<span class="text-xs text-muted-foreground">Waiting on “{queue.queue}”</span>
				<span class="text-2xl font-semibold">{whole(queue.pending)}</span>
			</div>
			<div class="flex flex-col gap-1 rounded-xl border bg-card p-4">
				<span class="text-xs text-muted-foreground">In progress</span>
				<span class="text-2xl font-semibold">{whole(queue.processing)}</span>
			</div>
			<div class="flex flex-col gap-1 rounded-xl border bg-card p-4">
				<span class="text-xs text-muted-foreground">Scheduler</span>
				<span
					class="flex items-center gap-1.5 text-sm font-medium {scheduler.tone === 'good'
						? 'text-gain'
						: scheduler.tone === 'bad'
							? 'text-loss'
							: 'text-amber-700 dark:text-amber-400'}"
				>
					{#if scheduler.tone === 'good'}<CircleCheck
							class="size-4"
						/>{:else if scheduler.tone === 'bad'}<CircleAlert class="size-4" />{:else}<TriangleAlert
							class="size-4"
						/>{/if}
					<span>{scheduler.label}</span>
				</span>
				<span class="text-xs text-muted-foreground">
					{queue.schedulerLastSeenAt
						? `Last seen ${formatRelative(queue.schedulerLastSeenAt)}`
						: 'No heartbeat recorded'}
				</span>
			</div>
		</section>

		<Card.Root>
			<Card.Header>
				<Card.Title>Credentials expiring</Card.Title>
				<Card.Description>
					Platform and service tokens that have expired or will within two weeks. An expired
					platform token stops collection, and missed days of views and clones cannot be recovered.
				</Card.Description>
			</Card.Header>
			<Card.Content>
				{#if expiring.length === 0}
					<p class="flex items-center gap-2 text-sm text-muted-foreground">
						<CircleCheck class="size-4 text-gain" /> Nothing expires in the next two weeks.
					</p>
				{:else}
					<ul class="flex flex-col divide-y text-sm">
						{#each expiring as item (item.key)}
							<li class="flex flex-wrap items-center justify-between gap-2 py-2">
								<span class="flex min-w-0 items-center gap-2">
									{#if item.expired}<CircleAlert
											class="size-4 shrink-0 text-loss"
										/>{:else}<TriangleAlert
											class="size-4 shrink-0 text-amber-700 dark:text-amber-400"
										/>{/if}
									<span class="text-muted-foreground">{item.kind}</span>
									<span class="truncate font-medium">{item.name}</span>
								</span>
								<span class="flex items-center gap-3">
									<span class={item.expired ? 'text-loss' : 'text-amber-700 dark:text-amber-400'}>
										{item.expired ? 'Expired' : 'Expires'}
										{formatRelative(item.expiresAt)}
									</span>
									<a href={item.href} class="text-xs underline underline-offset-2">Replace</a>
								</span>
							</li>
						{/each}
					</ul>
				{/if}
			</Card.Content>
		</Card.Root>

		<Card.Root>
			<Card.Header>
				<Card.Title>Recent failures</Card.Title>
				<Card.Action>
					<Button
						variant="outline"
						size="sm"
						onclick={() => (clearing = true)}
						disabled={!failures.length || data.loading || dismissing !== null}
					>
						Clear all
					</Button>
				</Card.Action>
				<Card.Description>
					Collections and backups that exhausted their retries, newest first. Critical ones need a
					person, usually a token. Showing up to 50; dismiss failures once resolved.
				</Card.Description>
			</Card.Header>
			<Card.Content>
				{#if failures.length === 0}
					<p class="flex items-center gap-2 text-sm text-muted-foreground">
						<CircleCheck class="size-4 text-gain" /> No failures recorded.
					</p>
				{:else}
					<TableViewport label="Recent job failures" class="max-h-[min(24rem,65dvh)]">
						<table class="w-full min-w-[640px] text-sm">
							<caption class="sr-only">Recent job failures</caption>
							<thead class="sticky top-0 bg-muted text-xs text-muted-foreground">
								<tr>
									<th scope="col" class="px-3 py-2 text-left font-medium">Severity</th>
									<th scope="col" class="px-3 py-2 text-left font-medium">Subject</th>
									<th scope="col" class="px-3 py-2 text-left font-medium">Job</th>
									<th scope="col" class="px-3 py-2 text-left font-medium">Cause</th>
									<th scope="col" class="px-3 py-2 text-right font-medium">When</th>
									<th scope="col" class="px-3 py-2 text-right font-medium">Action</th>
								</tr>
							</thead>
							<tbody>
								{#each failures as failure (failure.id ?? failure.failedAt + failure.subject)}
									{@const key = failure.id ?? failure.failedAt + failure.subject}
									<tr class="border-t align-top">
										<td class="px-3 py-2 whitespace-nowrap">
											<span
												class="inline-flex items-center gap-1 text-xs font-medium {failure.severity ===
												'critical'
													? 'text-loss'
													: 'text-amber-700 dark:text-amber-400'}"
											>
												{#if failure.severity === 'critical'}<CircleAlert
														class="size-3.5"
													/>{:else}<TriangleAlert class="size-3.5" />{/if}
												{failure.severity}
											</span>
										</td>
										<td class="max-w-64 truncate px-3 py-2 font-medium" title={failure.subject}>
											{failure.subject}
										</td>
										<td
											class="max-w-48 truncate px-3 py-2 text-muted-foreground"
											title={failure.job}
										>
											{failure.job}
										</td>
										<td class="px-3 py-2">
											<button
												type="button"
												class="text-left font-mono text-xs hover:underline"
												aria-expanded={expanded === key}
												onclick={() => (expanded = expanded === key ? null : key)}
											>
												{failure.identifier}
											</button>
											{#if expanded === key}
												<p
													class="mt-1 max-w-prose text-xs [overflow-wrap:anywhere] whitespace-pre-line text-muted-foreground"
												>
													{failure.details}
												</p>
											{/if}
										</td>
										<td
											class="px-3 py-2 text-right text-xs whitespace-nowrap text-muted-foreground"
											title={formatDate(failure.failedAt)}
										>
											{formatRelative(failure.failedAt)}
										</td>
										<td class="px-3 py-2 text-right">
											<Button
												variant="ghost"
												size="sm"
												disabled={!failure.id || dismissing !== null || data.loading}
												aria-label={`Dismiss failure for ${failure.subject}`}
												onclick={() => failure.id && dismissFailure(failure.id)}
											>
												{dismissing === failure.id ? 'Dismissing…' : 'Dismiss'}
											</Button>
										</td>
									</tr>
								{/each}
							</tbody>
						</table>
					</TableViewport>
				{/if}
			</Card.Content>
		</Card.Root>

		<Card.Root>
			<Card.Header>
				<Card.Title>Watermarks</Card.Title>
				<Card.Description>
					How far each rolling metric has been folded into its all-time total. Days after this are
					not yet counted.
				</Card.Description>
			</Card.Header>
			<Card.Content>
				{#if watermarks.length === 0}
					<p class="text-sm text-muted-foreground">No rolling metrics have been counted yet.</p>
				{:else}
					<TableViewport
						label="Watermarks per resource and metric"
						class="max-h-[min(24rem,65dvh)]"
					>
						<table class="w-full text-sm">
							<caption class="sr-only">Watermarks per resource and metric</caption>
							<thead class="sticky top-0 bg-muted text-xs text-muted-foreground">
								<tr>
									<th scope="col" class="px-3 py-2 text-left font-medium">Resource</th>
									<th scope="col" class="px-3 py-2 text-left font-medium">Metric</th>
									<th scope="col" class="px-3 py-2 text-right font-medium">Counted through</th>
								</tr>
							</thead>
							<tbody>
								{#each [...watermarks].sort( (a, b) => a.countedThrough.localeCompare(b.countedThrough) ) as mark (mark.id ?? mark.resourceID + mark.type)}
									<tr class="border-t">
										<td class="max-w-64 truncate px-3 py-1.5" title={mark.resourceName}>
											{mark.resourceName}
										</td>
										<td class="px-3 py-1.5 text-muted-foreground">{metricLabel(mark.type)}</td>
										<td class="px-3 py-1.5 text-right">{formatDate(mark.countedThrough)}</td>
									</tr>
								{/each}
							</tbody>
						</table>
					</TableViewport>
				{/if}
			</Card.Content>
		</Card.Root>
	{/if}
</div>

<ConfirmAction
	bind:open={clearing}
	title="Clear all failures?"
	description="Permanently remove all recorded failures, including older entries outside the 50 shown here. New failures will still appear."
	confirmLabel="Clear all failures"
	onconfirm={async () => {
		await adminApi.clearFailures();
		expanded = null;
		toast.success('All failures cleared');
		data.refresh();
	}}
/>
