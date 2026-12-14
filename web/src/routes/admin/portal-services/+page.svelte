<script lang="ts">
	import TableViewport from '#lib/components/table-viewport.svelte';
	import { toast } from 'svelte-sonner';
	import { Plus, Upload } from '@lucide/svelte';
	import { Button } from '#lib/components/ui/button/index.ts';
	import { Input } from '#lib/components/ui/input/index.ts';
	import { Skeleton } from '#lib/components/ui/skeleton/index.ts';
	import { Textarea } from '#lib/components/ui/textarea/index.ts';
	import ConfirmAction from '#lib/components/admin/confirm-action.svelte';
	import Field from '#lib/components/admin/field.svelte';
	import FormSheet from '#lib/components/admin/form-sheet.svelte';
	import ResourcePicker from '#lib/components/admin/resource-picker.svelte';
	import RowActions from '#lib/components/admin/row-actions.svelte';
	import SortHeader from '#lib/components/admin/sort-header.svelte';
	import TableToolbar from '#lib/components/admin/table-toolbar.svelte';
	import LoadError from '#lib/components/load-error.svelte';
	import { adminApi } from '#lib/admin/api.ts';
	import type { PortalService } from '#lib/api/types.ts';
	import { ApiError } from '#lib/api/client.ts';
	import { formatDate, pluralize } from '#lib/format.ts';
	import { PORTAL_ID, entryToLine, parsePortalServiceList } from '#lib/portal-services.ts';
	import { query } from '#lib/query.svelte.ts';
	import { TableControls } from '#lib/table-controls.svelte.ts';

	/**
	 * The services the portal may report visits for. A visit naming anything else is refused, so
	 * this list is what keeps made-up names out of the Usage page.
	 */
	const data = query(async () => {
		const [services, resources, activity] = await Promise.all([
			adminApi.portalServices(),
			adminApi.resources(),
			adminApi.portalServiceActivity()
		]);
		return { services, resources, activity };
	});

	/**
	 * Whether visits reach each service. During a rollout this is the check that the portal is
	 * wired up: a service still at "No visits yet" a day after the portal change is not sending.
	 */
	const activityOf = (portalID: string) => data.data?.activity.find((a) => a.portalID === portalID);

	/** A UTC day as "Today", "Yesterday" or "N days ago", counted in UTC like the visits are. */
	function lastVisit(day: string | null | undefined): string {
		if (!day) return 'No visits yet';
		const today = new Date().toISOString().slice(0, 10);
		const days = Math.round((Date.parse(today) - Date.parse(day)) / 86_400_000);
		return days <= 0 ? 'Today' : days === 1 ? 'Yesterday' : `${days} days ago`;
	}

	let importOpen = $state(false);
	let list = $state('');
	const parsed = $derived(parsePortalServiceList(list));

	let sheetOpen = $state(false);
	let editing = $state<PortalService | null>(null);
	let portalID = $state('');
	let name = $state('');
	let resourceID = $state('');
	let isPublic = $state(false);
	let removing = $state<PortalService | null>(null);
	let confirmOpen = $state(false);

	function open(service: PortalService | null) {
		editing = service;
		portalID = service?.portalID ?? '';
		name = service?.name ?? '';
		resourceID = service?.resourceID?.toLowerCase() ?? '';
		isPublic = service?.isPublic ?? false;
		sheetOpen = true;
	}

	const resourceName = (id: string | null | undefined) =>
		id
			? (data.data?.resources.find((r) => r.id?.toLowerCase() === id.toLowerCase())?.name ?? '—')
			: '—';

	const table = new TableControls<PortalService>({
		search: (s) => `${s.name} ${s.portalID} ${resourceName(s.resourceID)}`,
		columns: {
			name: { value: (s) => s.name },
			portalID: { value: (s) => s.portalID },
			resource: { value: (s) => (s.resourceID ? resourceName(s.resourceID) : null) },
			signedOut: { value: (s) => (s.isPublic ? 'Counted' : 'Refused') },
			lastVisit: {
				value: (s) => {
					const day = activityOf(s.portalID)?.lastVisitDay;
					return day ? new Date(day) : null;
				},
				firstDirection: 'desc'
			},
			today: { value: (s) => activityOf(s.portalID)?.todayOpened ?? 0, firstDirection: 'desc' },
			since: { value: (s) => (s.createdAt ? new Date(s.createdAt) : null), firstDirection: 'desc' }
		},
		defaultSort: { key: 'name', direction: 'asc' },
		filters: [
			{
				key: 'signedOut',
				label: 'Signed-out visits',
				allLabel: 'Public and private',
				options: [
					{ value: 'public', label: 'Public pages' },
					{ value: 'private', label: 'Signed-in only' }
				],
				value: (s) => (s.isPublic ? 'public' : 'private')
			},
			{
				key: 'activity',
				label: 'Activity',
				allLabel: 'Any activity',
				options: [
					{ value: 'visited', label: 'Visited' },
					{ value: 'never', label: 'No visits yet' }
				],
				value: (s) => (activityOf(s.portalID)?.lastVisitDay ? 'visited' : 'never')
			}
		]
	});
	const rows = $derived(table.apply(data.data?.services ?? []));
</script>

<div class="flex flex-col gap-5">
	<div class="flex flex-wrap items-end justify-between gap-3">
		<div>
			<h1 class="text-xl font-semibold tracking-tight">Portal services</h1>
			<p class="text-sm text-muted-foreground">
				The TapisUI services whose visits are counted. Visits to anything else are refused.
			</p>
		</div>
		<div class="flex gap-2">
			<Button variant="outline" onclick={() => ((list = ''), (importOpen = true))}>
				<Upload /> Import list
			</Button>
			<Button onclick={() => open(null)}><Plus /> Add service</Button>
		</div>
	</div>

	{#if data.error && !data.data}
		<LoadError error={data.error} retry={data.refresh} />
	{:else if !data.data}
		<Skeleton class="h-40 rounded-xl" />
	{:else}
		<TableToolbar
			controls={table}
			label="portal services"
			placeholder="Search by name, portal id or resource"
			shown={rows.length}
			total={data.data.services.length}
		/>
		<TableViewport label="Portal services" class="rounded-xl bg-card">
			<table class="w-full min-w-[780px] text-sm">
				<caption class="sr-only">Portal services</caption>
				<thead class="bg-muted text-xs text-muted-foreground">
					<tr>
						<SortHeader controls={table} key="name" label="Name" />
						<SortHeader controls={table} key="portalID" label="Portal id" />
						<SortHeader controls={table} key="resource" label="Resource" />
						<SortHeader controls={table} key="signedOut" label="Signed-out visits" />
						<SortHeader controls={table} key="lastVisit" label="Last visit" />
						<SortHeader controls={table} key="today" label="Today" align="right" />
						<SortHeader controls={table} key="since" label="Counted since" align="right" />
						<th scope="col" class="w-10 px-2 py-2"><span class="sr-only">Actions</span></th>
					</tr>
				</thead>
				<tbody>
					{#each rows as service (service.id)}
						<tr class="border-t">
							<td class="px-4 py-2 font-medium whitespace-nowrap">{service.name}</td>
							<td class="px-4 py-2 font-mono text-xs whitespace-nowrap">{service.portalID}</td>
							<td class="px-4 py-2 text-muted-foreground">{resourceName(service.resourceID)}</td>
							<td class="px-4 py-2 text-muted-foreground">
								{service.isPublic ? 'Counted' : 'Refused'}
							</td>
							<td
								class="px-4 py-2 whitespace-nowrap {activityOf(service.portalID)?.lastVisitDay
									? ''
									: 'text-muted-foreground'}"
							>
								{lastVisit(activityOf(service.portalID)?.lastVisitDay)}
							</td>
							<td
								class="px-4 py-2 text-right whitespace-nowrap tabular-nums"
								title="Opened and used today, UTC, signed in and out"
							>
								{activityOf(service.portalID)?.todayOpened ?? 0} opened · {activityOf(
									service.portalID
								)?.todayUsed ?? 0} used
							</td>
							<td class="px-4 py-2 text-right whitespace-nowrap text-muted-foreground">
								{formatDate(service.createdAt)}
							</td>
							<td class="px-2 py-1 text-right">
								<RowActions
									label={service.name}
									actions={[
										{ label: 'Edit', onselect: () => open(service) },
										{
											label: 'Remove',
											destructive: true,
											onselect: () => ((removing = service), (confirmOpen = true))
										}
									]}
								/>
							</td>
						</tr>
					{:else}
						<tr>
							<td colspan="8" class="px-4 py-8 text-center text-muted-foreground">
								{table.narrowed
									? 'Nothing matches.'
									: 'No services yet. Add each TapisUI service id the portal registers.'}
							</td>
						</tr>
					{/each}
				</tbody>
			</table>
		</TableViewport>
	{/if}
</div>

<FormSheet
	bind:open={sheetOpen}
	title={editing ? `Edit ${editing.name}` : 'Add service'}
	description={editing
		? 'The portal id cannot change: the portal names the service by it.'
		: 'Visits are counted from today.'}
	submitLabel={editing ? 'Save' : 'Add service'}
	validate={() =>
		!editing && !PORTAL_ID.test(portalID.trim())
			? 'The portal id is lowercase letters, digits and single hyphens.'
			: name.trim()
				? null
				: 'Enter a name.'}
	onsubmit={async () => {
		const body = {
			portalID: editing?.portalID ?? portalID.trim(),
			name: name.trim(),
			resourceID: resourceID || undefined,
			isPublic
		};
		if (editing) await adminApi.updatePortalService(editing.id, body);
		else await adminApi.createPortalService(body);
		toast.success(editing ? `Saved ${body.name}` : `${body.name} is now counted`);
		data.refresh();
	}}
>
	{#if !editing}
		<Field
			id="service-portal-id"
			label="Portal id"
			hint="The id in the portal's registerService call, such as smart-labeler."
		>
			<Input
				id="service-portal-id"
				bind:value={portalID}
				autocomplete="off"
				spellcheck={false}
				placeholder="smart-labeler"
			/>
		</Field>
	{/if}
	<Field id="service-name" label="Name">
		<Input id="service-name" bind:value={name} autocomplete="off" placeholder="Smart Labeler" />
	</Field>
	<Field id="service-resource" label="Resource" hint="Optional. The catalog entry this service is.">
		<ResourcePicker
			id="service-resource"
			resources={data.data?.resources ?? []}
			bind:value={resourceID}
		/>
	</Field>
	<label class="flex items-start gap-2 text-sm">
		<input type="checkbox" bind:checked={isPublic} class="mt-1" />
		<span>
			Public page
			<span class="block text-xs text-muted-foreground">
				Signed-out visitors can open it in the portal. Their visits are counted apart and are not
				verified.
			</span>
		</span>
	</label>
</FormSheet>

<FormSheet
	bind:open={importOpen}
	title="Import services"
	description="Adds each portal id, or renames one already listed. Resource links are kept."
	submitLabel={parsed.services.length ? `Import ${parsed.services.length}` : 'Import'}
	validate={() =>
		parsed.problems.length
			? `Line ${parsed.problems[0].line}: ${parsed.problems[0].reason}.`
			: parsed.services.length
				? null
				: 'Paste at least one line.'}
	onsubmit={async () => {
		try {
			const { imported } = await adminApi.importPortalServices(parsed.services);
			toast.success(`Imported ${pluralize(imported, 'service')}`);
		} catch (e) {
			// The server numbers entries as sent; header and blank lines make that differ from
			// the line the administrator is looking at.
			if (e instanceof ApiError) {
				throw new ApiError(e.status, entryToLine(e.reason, parsed.lines), e.requestID);
			}
			throw e;
		}
		data.refresh();
	}}
>
	<Field
		id="service-list"
		label="List"
		hint="One per line: portal id, public or private, name. Public means signed-out visitors can open it."
	>
		<Textarea
			id="service-list"
			bind:value={list}
			rows={10}
			spellcheck={false}
			class="font-mono text-xs"
			placeholder={'insights,public,Insights\nsmart-labeler,private,Smart Labeler'}
		/>
	</Field>
	{#if parsed.problems.length > 1}
		<p class="text-xs text-muted-foreground">
			{parsed.problems.length} lines need fixing before importing.
		</p>
	{/if}
</FormSheet>

<ConfirmAction
	bind:open={confirmOpen}
	title="Remove {removing?.name}?"
	description="Only a service with no visits can be removed. The portal's visits to it are refused from then on."
	confirmLabel="Remove"
	onconfirm={async () => {
		await adminApi.deletePortalService(removing!.id);
		toast.success(`Removed ${removing?.name}`);
		data.refresh();
	}}
/>
