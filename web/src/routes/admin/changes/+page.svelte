<script lang="ts">
	import TableViewport from '#lib/components/table-viewport.svelte';
	import { RefreshCw } from '@lucide/svelte';
	import { Button } from '#lib/components/ui/button/index.ts';
	import { Input } from '#lib/components/ui/input/index.ts';
	import { Skeleton } from '#lib/components/ui/skeleton/index.ts';
	import LoadError from '#lib/components/load-error.svelte';
	import { adminApi } from '#lib/admin/api.ts';
	import type { AdminAuditEvent } from '#lib/api/types.ts';
	import { formatDate, formatRelative } from '#lib/format.ts';
	import { query } from '#lib/query.svelte.ts';

	/**
	 * Who changed what, and when: every write an administrator made through the API.
	 *
	 * The server records the route and path, never the request body, so a vault token or a
	 * minted service token never lands here. A refused change is listed too, with its status.
	 */
	const data = query(() => adminApi.audit(500));

	let filter = $state('');
	const rows = $derived(
		(data.data ?? []).filter((e) =>
			// The Action column's words too, so "Removed" finds what the table calls removed.
			`${e.actor} ${action(e)} ${e.method} ${e.path}`.toLowerCase().includes(filter.toLowerCase())
		)
	);

	const VERBS: Record<string, string> = {
		POST: 'Added',
		PUT: 'Replaced',
		PATCH: 'Changed',
		DELETE: 'Removed'
	};

	/** "Added · resources", read from the route's first segment after `/api`. */
	function action(event: AdminAuditEvent): string {
		const area = event.route.split('/').filter(Boolean)[1] ?? event.route;
		return `${VERBS[event.method] ?? event.method} · ${area.replaceAll('-', ' ')}`;
	}
</script>

<div class="flex flex-col gap-5">
	<div class="flex flex-wrap items-end justify-between gap-3">
		<div>
			<h1 class="text-xl font-semibold tracking-tight">Changes</h1>
			<p class="max-w-2xl text-sm text-muted-foreground">
				The 500 newest changes administrators made, newest first. Request contents are never kept.
			</p>
		</div>
		<Button variant="outline" size="sm" onclick={data.refresh} disabled={data.loading}>
			<RefreshCw class={data.loading ? 'animate-spin' : ''} /> Refresh
		</Button>
	</div>

	{#if data.error && !data.data}
		<LoadError error={data.error} retry={data.refresh} />
	{:else if !data.data}
		<Skeleton class="h-96 rounded-xl" />
	{:else}
		<Input
			class="max-w-sm"
			placeholder="Filter by person, action or path"
			aria-label="Filter changes"
			bind:value={filter}
		/>
		<TableViewport label="Administrators' changes" class="rounded-xl bg-card">
			<table class="w-full min-w-[720px] text-sm">
				<caption class="sr-only">Administrators' changes, newest first</caption>
				<thead class="bg-muted text-xs text-muted-foreground">
					<tr>
						<th scope="col" class="px-4 py-2 text-left font-medium">When</th>
						<th scope="col" class="px-4 py-2 text-left font-medium">Who</th>
						<th scope="col" class="px-4 py-2 text-left font-medium">Action</th>
						<th scope="col" class="px-4 py-2 text-left font-medium">Path</th>
						<th scope="col" class="px-4 py-2 text-right font-medium">Result</th>
					</tr>
				</thead>
				<tbody>
					{#each rows as event (event.id)}
						<tr class="border-t">
							<td
								class="px-4 py-2 whitespace-nowrap text-muted-foreground"
								title={formatDate(event.createdAt)}
							>
								{formatRelative(event.createdAt)}
							</td>
							<td class="px-4 py-2 font-medium">{event.actor}</td>
							<td class="px-4 py-2 whitespace-nowrap">{action(event)}</td>
							<td
								class="max-w-56 truncate px-4 py-2 font-mono text-xs text-muted-foreground"
								title={event.path}
							>
								{event.path}
							</td>
							<td
								class="numeric px-4 py-2 text-right {event.status >= 400
									? 'text-loss'
									: 'text-muted-foreground'}"
							>
								{event.status >= 400 ? `Refused (${event.status})` : 'Done'}
							</td>
						</tr>
					{:else}
						<tr>
							<td colspan="5" class="px-4 py-10 text-center text-muted-foreground">
								{filter ? 'No changes match.' : 'No changes recorded yet.'}
							</td>
						</tr>
					{/each}
				</tbody>
			</table>
		</TableViewport>
	{/if}
</div>
