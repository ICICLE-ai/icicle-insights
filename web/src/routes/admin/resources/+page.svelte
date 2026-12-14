<script lang="ts">
	import TableViewport from '#lib/components/table-viewport.svelte';
	import { toast } from 'svelte-sonner';
	import { Plus } from '@lucide/svelte';
	import { Button } from '#lib/components/ui/button/index.ts';
	import { Input } from '#lib/components/ui/input/index.ts';
	import * as Select from '#lib/components/ui/select/index.ts';
	import { Skeleton } from '#lib/components/ui/skeleton/index.ts';
	import ConfirmAction from '#lib/components/admin/confirm-action.svelte';
	import Field from '#lib/components/admin/field.svelte';
	import FormSheet from '#lib/components/admin/form-sheet.svelte';
	import RowActions from '#lib/components/admin/row-actions.svelte';
	import SortHeader from '#lib/components/admin/sort-header.svelte';
	import TableToolbar from '#lib/components/admin/table-toolbar.svelte';
	import LoadError from '#lib/components/load-error.svelte';
	import PlatformDot from '#lib/components/platform-dot.svelte';
	import { adminApi, MAX_CADENCE_DAYS } from '#lib/admin/api.ts';
	import { collectBlockedReason, HAS_COLLECTOR } from '#lib/admin/collect.ts';
	import type { JobFailureInsight } from '#lib/api/types.ts';
	import { ApiError } from '#lib/api/client.ts';
	import type { Account, Resource, ResourceType } from '#lib/api/types.ts';
	import {
		formatRelative,
		KIND_LABELS,
		kindLabel,
		PLATFORM_ORDER,
		platformLabel,
		pluralize
	} from '#lib/format.ts';
	import { TableControls } from '#lib/table-controls.svelte.ts';
	import { query } from '#lib/query.svelte.ts';

	/**
	 * The collectable catalog. Adding a resource collects it straight away and then on its cadence;
	 * the cadence is capped per platform so a missed sweep can't outrun the platform's retention
	 * window (seven days for GitHub traffic, whose window is fourteen).
	 */
	const data = query(async () => {
		const [resources, accounts, failures] = await Promise.all([
			adminApi.resources(),
			adminApi.accounts(),
			adminApi.failures(200)
		]);
		const accountByID = new Map(accounts.map((a) => [a.id?.toLowerCase() ?? '', a]));
		// Every failure per resource, newest first as the server lists them.
		const failureByID = new Map<string, JobFailureInsight[]>();
		for (const f of failures) {
			const key = f.resourceID?.toLowerCase();
			if (key) failureByID.set(key, [...(failureByID.get(key) ?? []), f]);
		}
		return { resources, accounts, accountByID, failureByID };
	});

	type Status = { label: string; tone: 'good' | 'bad' | 'muted'; title?: string };

	/**
	 * Whether a resource is actually collecting, from its last success and its newest failure.
	 *
	 * **Next collection** alone said when a sweep would try, not whether the last try worked. A
	 * failure newer than the last success means it is failing now; the failure stays on Operations
	 * for the details.
	 *
	 * "Failing since" dates from the oldest failure after the last success, not the newest: a
	 * GitHub resource failing for ten days must not read "2 hours ago" when its 14-day traffic
	 * window is nearly gone. The hover text is the newest failure's details.
	 */
	function statusOf(resource: Resource, platform: string | undefined): Status {
		if (platform && HAS_COLLECTOR[platform as keyof typeof HAS_COLLECTOR] === false)
			return {
				label: 'Not collected',
				tone: 'muted',
				title: 'This platform is tracked, not collected'
			};
		const last = resource.lastCollectedAt ? Date.parse(resource.lastCollectedAt) : null;
		const failing = (data.data?.failureByID.get(resource.id?.toLowerCase() ?? '') ?? []).filter(
			(f) => last === null || Date.parse(f.failedAt) > last
		);
		if (failing.length > 0)
			return {
				label: `Failing since ${formatRelative(failing[failing.length - 1].failedAt)}`,
				tone: 'bad',
				title: failing[0].details
			};
		if (last !== null)
			return { label: `OK ${formatRelative(resource.lastCollectedAt)}`, tone: 'good' };
		return { label: 'Not collected yet', tone: 'muted' };
	}

	const ownerOf = (r: Resource) => data.data?.accountByID.get(r.accountID?.toLowerCase() ?? '');
	/** The status filter's groups. "Failing" is the one an administrator looks for. */
	function statusGroup(r: Resource): string {
		const status = statusOf(r, ownerOf(r)?.platform);
		if (status.tone === 'bad') return 'failing';
		if (status.tone === 'good') return 'ok';
		return status.label === 'Not collected' ? 'tracked' : 'pending';
	}

	const table = new TableControls<Resource>({
		search: (r) => {
			const owner = ownerOf(r);
			return `${r.name} ${kindLabel(r.type)} ${r.type} ${owner?.name ?? ''} ${platformLabel(owner?.platform)}`;
		},
		columns: {
			name: { value: (r) => r.name },
			kind: { value: (r) => kindLabel(r.type) },
			account: { value: (r) => ownerOf(r)?.name },
			cadence: { value: (r) => r.collectionIntervalDays ?? 7, firstDirection: 'desc' },
			last: {
				value: (r) => (r.lastCollectedAt ? new Date(r.lastCollectedAt) : null),
				firstDirection: 'desc'
			},
			next: { value: (r) => (r.nextCollectionAt ? new Date(r.nextCollectionAt) : null) }
		},
		defaultSort: { key: 'name', direction: 'asc' },
		get filters() {
			const resources = data.data?.resources ?? [];
			const platforms = new Set(resources.map((r) => ownerOf(r)?.platform));
			const kinds = new Set(resources.map((r) => r.type));
			return [
				{
					key: 'platform',
					label: 'Platform',
					allLabel: 'Every platform',
					options: PLATFORM_ORDER.filter((p) => platforms.has(p)).map((p) => ({
						value: p,
						label: platformLabel(p)
					})),
					value: (r: Resource) => ownerOf(r)?.platform
				},
				{
					key: 'kind',
					label: 'Kind',
					allLabel: 'Every kind',
					options: (Object.keys(KIND_LABELS) as ResourceType[])
						.filter((k) => kinds.has(k))
						.map((k) => ({ value: k, label: kindLabel(k) })),
					value: (r: Resource) => r.type
				},
				{
					key: 'status',
					label: 'Status',
					allLabel: 'Every status',
					options: [
						{ value: 'failing', label: 'Failing' },
						{ value: 'ok', label: 'Collecting' },
						{ value: 'pending', label: 'Not collected yet' },
						{ value: 'tracked', label: 'Tracked only' }
					],
					value: statusGroup
				}
			];
		}
	});
	const rows = $derived(table.apply(data.data?.resources ?? []));

	// One sheet for create and edit: editing can't move a resource between accounts (the API
	// refuses), so the account picker only appears when creating.
	let sheetOpen = $state(false);
	let editing = $state<Resource | null>(null);
	let accountID = $state('');
	let name = $state('');
	let kind = $state<ResourceType>('repository');
	let cadence = $state('7');

	const account = $derived<Account | undefined>(
		data.data?.accountByID.get((editing?.accountID ?? accountID).toLowerCase())
	);
	const maxCadence = $derived(account?.platform ? MAX_CADENCE_DAYS[account.platform] : 30);

	function openCreate() {
		editing = null;
		accountID = data.data?.accounts[0]?.id ?? '';
		name = '';
		kind = 'repository';
		cadence = '7';
		sheetOpen = true;
	}

	function openEdit(resource: Resource) {
		editing = resource;
		name = resource.name ?? '';
		kind = resource.type ?? 'repository';
		cadence = String(resource.collectionIntervalDays ?? 7);
		sheetOpen = true;
	}

	function validate(): string | null {
		if (!editing && !accountID) return 'Choose the account that owns this resource.';
		if (!name.trim()) return 'Enter the resource name.';
		const days = Number(cadence);
		if (!Number.isInteger(days) || days < 1 || days > maxCadence)
			return `Cadence must be a whole number of days from 1 to ${maxCadence} on this platform.`;
		return null;
	}

	let deleting = $state<Resource | null>(null);
	let confirmOpen = $state(false);

	/**
	 * Queues one collection now. No confirmation, unlike delete: nothing is lost by it, and a second
	 * job for the same resource is safe because collectors are built to run twice.
	 *
	 * The refresh shows the lease the server booked, so **Next collection** moves a cadence out.
	 */
	async function collect(resource: Resource) {
		try {
			await adminApi.collectResource(resource.id!);
			toast.success(`Collection queued for ${resource.name}`);
			data.refresh();
		} catch (e) {
			toast.error(e instanceof ApiError ? e.reason : 'The collection could not be queued.');
		}
	}
</script>

<div class="flex flex-col gap-5">
	<div class="flex flex-wrap items-end justify-between gap-3">
		<div>
			<h1 class="text-xl font-semibold tracking-tight">Resources</h1>
			<p class="text-sm text-muted-foreground">
				{data.data ? pluralize(data.data.resources.length, 'resource') : ''} under collection. Each is
				collected on its own cadence.
			</p>
		</div>
		<Button onclick={openCreate} disabled={!data.data?.accounts.length}>
			<Plus /> Add resource
		</Button>
	</div>

	{#if data.error && !data.data}
		<LoadError error={data.error} retry={data.refresh} />
	{:else if !data.data}
		<Skeleton class="h-96 rounded-xl" />
	{:else}
		<TableToolbar
			controls={table}
			label="resources"
			placeholder="Search by name, kind or account"
			shown={rows.length}
			total={data.data.resources.length}
		/>
		<TableViewport label="Resources under collection" class="rounded-xl bg-card">
			<table class="w-full min-w-[900px] text-sm">
				<caption class="sr-only">Resources under collection</caption>
				<thead class="bg-muted text-xs text-muted-foreground">
					<tr>
						<SortHeader controls={table} key="name" label="Resource" />
						<SortHeader controls={table} key="kind" label="Kind" />
						<SortHeader controls={table} key="account" label="Account" />
						<SortHeader controls={table} key="cadence" label="Cadence" align="right" />
						<SortHeader controls={table} key="last" label="Last collection" />
						<SortHeader controls={table} key="next" label="Next collection" align="right" />
						<th scope="col" class="w-10 px-2 py-2"><span class="sr-only">Actions</span></th>
					</tr>
				</thead>
				<tbody>
					{#each rows as resource (resource.id)}
						{@const owner = data.data.accountByID.get(resource.accountID?.toLowerCase() ?? '')}
						{@const status = statusOf(resource, owner?.platform)}
						<tr class="border-t">
							<td class="max-w-72 truncate px-4 py-2 font-medium" title={resource.name}>
								{resource.name}
							</td>
							<td class="px-4 py-2 whitespace-nowrap text-muted-foreground">
								{kindLabel(resource.type)}
							</td>
							<td class="px-4 py-2">
								<span class="flex items-center gap-2">
									<PlatformDot platform={owner?.platform} /><span
										class="max-w-48 truncate text-muted-foreground"
										title={owner?.name}
									>
										{owner?.name}
									</span>
								</span>
							</td>
							<td class="numeric px-4 py-2 text-right">
								{pluralize(resource.collectionIntervalDays ?? 7, 'day')}
							</td>
							<td
								class="px-4 py-2 whitespace-nowrap {status.tone === 'bad'
									? 'text-loss'
									: status.tone === 'muted'
										? 'text-muted-foreground'
										: ''}"
								title={status.title}
							>
								{#if status.tone === 'bad'}<a href="/admin" class="underline underline-offset-2">
										{status.label}
									</a>{:else}{status.label}{/if}
							</td>
							<td class="px-4 py-2 text-right text-muted-foreground">
								{resource.nextCollectionAt
									? formatRelative(resource.nextCollectionAt)
									: owner?.platform && HAS_COLLECTOR[owner.platform] === false
										? '—'
										: 'Not scheduled'}
							</td>
							<td class="px-2 py-1 text-right">
								<RowActions
									label={resource.name ?? 'resource'}
									actions={[
										{
											label: 'Collect now',
											blockedBecause: collectBlockedReason(owner),
											onselect: () => collect(resource)
										},
										{ label: 'Edit', onselect: () => openEdit(resource) },
										{
											label: 'Delete resource',
											destructive: true,
											onselect: () => ((deleting = resource), (confirmOpen = true))
										}
									]}
								/>
							</td>
						</tr>
					{:else}
						<tr>
							<td colspan="7" class="px-4 py-10 text-center text-muted-foreground">
								{table.narrowed ? 'Nothing matches.' : 'No resources yet.'}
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
	title={editing ? `Edit ${editing.name}` : 'Add resource'}
	description={editing
		? 'Name, kind and cadence. Moving a resource to another account means deleting and re-adding it.'
		: 'Collected right away, then on the cadence below.'}
	submitLabel={editing ? 'Save changes' : 'Add resource'}
	{validate}
	onsubmit={async () => {
		const body = { name: name.trim(), type: kind, collectionIntervalDays: Number(cadence) };
		if (editing) {
			await adminApi.updateResource(editing.id!, body);
			toast.success(`Saved ${body.name}`);
		} else {
			await adminApi.createResource({ ...body, accountID });
			toast.success(`Added ${body.name}; its first collection is queued`);
		}
		data.refresh();
	}}
>
	{#if !editing}
		<Field id="resource-account" label="Account">
			<Select.Root type="single" bind:value={accountID}>
				<Select.Trigger id="resource-account" class="w-full">
					{#if account}<PlatformDot platform={account.platform} /><span class="ml-1">
							{account.name}
						</span>{:else}Choose an account{/if}
				</Select.Trigger>
				<Select.Content>
					{#each data.data?.accounts ?? [] as a (a.id)}<Select.Item
							value={a.id!}
							label="{a.name} · {a.platform}"
						/>{/each}
				</Select.Content>
			</Select.Root>
		</Field>
	{/if}
	<Field
		id="resource-name"
		label="Name"
		hint="The repository, model or package name as it appears in its URL. Stored lowercase."
	>
		<Input id="resource-name" bind:value={name} placeholder="camera_trap" autocomplete="off" />
	</Field>
	<Field id="resource-kind" label="Kind">
		<Select.Root type="single" bind:value={kind}>
			<Select.Trigger id="resource-kind" class="w-full">{kindLabel(kind)}</Select.Trigger>
			<Select.Content>
				{#each Object.entries(KIND_LABELS) as [value, label] (value)}<Select.Item
						{value}
						{label}
					/>{/each}
			</Select.Content>
		</Select.Root>
	</Field>
	<Field
		id="resource-cadence"
		label="Collect every (days)"
		hint="1 to {maxCadence} days on {account?.platform ?? 'this platform'}."
	>
		<Input
			id="resource-cadence"
			type="number"
			min="1"
			max={maxCadence}
			step="1"
			bind:value={cadence}
		/>
	</Field>
</FormSheet>

<ConfirmAction
	bind:open={confirmOpen}
	title="Delete {deleting?.name}?"
	description="Collection stops and it leaves the dashboard. Its collected history stays in the database."
	confirmLabel="Delete resource"
	onconfirm={async () => {
		await adminApi.deleteResource(deleting!.id!);
		toast.success(`Deleted ${deleting?.name}`);
		data.refresh();
	}}
/>
