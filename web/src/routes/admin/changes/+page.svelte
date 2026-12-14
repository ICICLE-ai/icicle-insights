<script lang="ts">
	import TableViewport from '#lib/components/table-viewport.svelte';
	import { RefreshCw } from '@lucide/svelte';
	import { Button } from '#lib/components/ui/button/index.ts';
	import { Skeleton } from '#lib/components/ui/skeleton/index.ts';
	import SortHeader from '#lib/components/admin/sort-header.svelte';
	import TableToolbar from '#lib/components/admin/table-toolbar.svelte';
	import LoadError from '#lib/components/load-error.svelte';
	import { adminApi } from '#lib/admin/api.ts';
	import type { AdminAuditEvent } from '#lib/api/types.ts';
	import { formatDate, formatRelative } from '#lib/format.ts';
	import { query } from '#lib/query.svelte.ts';
	import { TableControls } from '#lib/table-controls.svelte.ts';

	/**
	 * Who changed what, and when: every write an administrator made through the API.
	 *
	 * The server records the route and path, never the request body, so a vault token or a
	 * minted service token never lands here. A refused change is listed too, with its status.
	 */
	const data = query(() => adminApi.audit(500));

	const areaOf = (event: AdminAuditEvent) =>
		(event.route.split('/').filter(Boolean)[1] ?? event.route).replaceAll('-', ' ');

	const table = new TableControls<AdminAuditEvent>({
		// The Action column's words too, so "Removed" finds what the table calls removed.
		search: (e) => `${e.actor} ${action(e)} ${e.method} ${e.path}`,
		columns: {
			when: { value: (e) => (e.createdAt ? new Date(e.createdAt) : null), firstDirection: 'desc' },
			who: { value: (e) => e.actor },
			action: { value: action },
			path: { value: (e) => e.path },
			result: { value: (e) => e.status, firstDirection: 'desc' }
		},
		defaultSort: { key: 'when', direction: 'desc' },
		get filters() {
			const events = data.data ?? [];
			const people = [...new Set(events.map((e) => e.actor))].sort((a, b) => a.localeCompare(b));
			const areas = [...new Set(events.map(areaOf))].sort((a, b) => a.localeCompare(b));
			return [
				{
					key: 'who',
					label: 'Who',
					allLabel: 'Everyone',
					options: people.map((p) => ({ value: p, label: p })),
					value: (e: AdminAuditEvent) => e.actor
				},
				{
					key: 'area',
					label: 'Area',
					allLabel: 'Every area',
					options: areas.map((a) => ({ value: a, label: a[0].toUpperCase() + a.slice(1) })),
					value: areaOf
				},
				{
					key: 'result',
					label: 'Result',
					allLabel: 'Any result',
					options: [
						{ value: 'done', label: 'Done' },
						{ value: 'refused', label: 'Refused' }
					],
					value: (e: AdminAuditEvent) => (e.status >= 400 ? 'refused' : 'done')
				}
			];
		}
	});
	const rows = $derived(table.apply(data.data ?? []));

	const VERBS: Record<string, string> = {
		POST: 'Added',
		PUT: 'Replaced',
		PATCH: 'Changed',
		DELETE: 'Removed'
	};

	/** "Added · resources", read from the route's first segment after `/api`. */
	function action(event: AdminAuditEvent): string {
		return `${VERBS[event.method] ?? event.method} · ${areaOf(event)}`;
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
		<TableToolbar
			controls={table}
			label="changes"
			placeholder="Search by person, action or path"
			shown={rows.length}
			total={data.data.length}
		/>
		<TableViewport label="Administrators' changes" class="rounded-xl bg-card">
			<table class="w-full min-w-[720px] text-sm">
				<caption class="sr-only">Administrators' changes</caption>
				<thead class="bg-muted text-xs text-muted-foreground">
					<tr>
						<SortHeader controls={table} key="when" label="When" />
						<SortHeader controls={table} key="who" label="Who" />
						<SortHeader controls={table} key="action" label="Action" />
						<SortHeader controls={table} key="path" label="Path" />
						<SortHeader controls={table} key="result" label="Result" align="right" />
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
								{table.narrowed ? 'No changes match.' : 'No changes recorded yet.'}
							</td>
						</tr>
					{/each}
				</tbody>
			</table>
		</TableViewport>
	{/if}
</div>
