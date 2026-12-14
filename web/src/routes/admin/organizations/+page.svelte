<script lang="ts">
	import TableViewport from '#lib/components/table-viewport.svelte';
	import { toast } from 'svelte-sonner';
	import { Plus, Upload } from '@lucide/svelte';
	import { Button } from '#lib/components/ui/button/index.ts';
	import { Input } from '#lib/components/ui/input/index.ts';
	import * as Select from '#lib/components/ui/select/index.ts';
	import { Skeleton } from '#lib/components/ui/skeleton/index.ts';
	import { Textarea } from '#lib/components/ui/textarea/index.ts';
	import ConfirmAction from '#lib/components/admin/confirm-action.svelte';
	import Field from '#lib/components/admin/field.svelte';
	import FormSheet from '#lib/components/admin/form-sheet.svelte';
	import RowActions from '#lib/components/admin/row-actions.svelte';
	import SortHeader from '#lib/components/admin/sort-header.svelte';
	import TableToolbar from '#lib/components/admin/table-toolbar.svelte';
	import LoadError from '#lib/components/load-error.svelte';
	import { adminApi } from '#lib/admin/api.ts';
	import type { Organization, OrganizationType } from '#lib/api/types.ts';
	import { formatDate, whole } from '#lib/format.ts';
	import { ORGANIZATION_TYPES, parseOrganizationList } from '#lib/organizations.ts';
	import { query } from '#lib/query.svelte.ts';
	import { TableControls } from '#lib/table-controls.svelte.ts';

	/**
	 * Names for the email domains visits record. A visit keeps only the domain of a signed-in
	 * visitor, such as osu.edu; this page turns that into "The Ohio State University, academia".
	 * Naming a domain relabels its past visits too, so the list can trail the visits safely.
	 */
	const data = query(async () => {
		const [organizations, unclassified] = await Promise.all([
			adminApi.organizations(),
			adminApi.unclassifiedDomains()
		]);
		return { organizations, unclassified };
	});

	const TYPES = Object.keys(ORGANIZATION_TYPES) as OrganizationType[];

	type Unnamed = { domain: string; visits: number };

	const table = new TableControls<Organization>({
		search: (o) => `${o.name} ${o.domain} ${ORGANIZATION_TYPES[o.type]}`,
		columns: {
			name: { value: (o) => o.name },
			domain: { value: (o) => o.domain },
			type: { value: (o) => ORGANIZATION_TYPES[o.type] },
			updated: {
				value: (o) => (o.updatedAt ? new Date(o.updatedAt) : null),
				firstDirection: 'desc'
			}
		},
		defaultSort: { key: 'name', direction: 'asc' },
		filters: [
			{
				key: 'type',
				label: 'Type',
				allLabel: 'Every type',
				options: TYPES.map((t) => ({ value: t, label: ORGANIZATION_TYPES[t] })),
				value: (o) => o.type
			}
		]
	});
	const rows = $derived(table.apply(data.data?.organizations ?? []));

	const unnamed = new TableControls<Unnamed>({
		search: (u) => u.domain,
		columns: {
			domain: { value: (u) => u.domain },
			visits: { value: (u) => u.visits, firstDirection: 'desc' }
		},
		defaultSort: { key: 'visits', direction: 'desc' }
	});
	const unnamedRows = $derived(unnamed.apply(data.data?.unclassified ?? []));

	let sheetOpen = $state(false);
	let editing = $state<Organization | null>(null);
	let domain = $state('');
	let name = $state('');
	let type = $state<OrganizationType>('academia');

	let importOpen = $state(false);
	let list = $state('');
	const parsed = $derived(parseOrganizationList(list));

	let removing = $state<Organization | null>(null);
	let confirmOpen = $state(false);

	function open(organization: Organization | null, forDomain = '') {
		editing = organization;
		domain = organization?.domain ?? forDomain;
		name = organization?.name ?? '';
		type = organization?.type ?? 'academia';
		sheetOpen = true;
	}
</script>

<div class="flex flex-col gap-5">
	<div class="flex flex-wrap items-end justify-between gap-3">
		<div>
			<h1 class="text-xl font-semibold tracking-tight">Organizations</h1>
			<p class="text-sm text-muted-foreground">
				Names and types for the email domains signed-in visitors come from.
			</p>
		</div>
		<div class="flex gap-2">
			<Button variant="outline" onclick={() => ((list = ''), (importOpen = true))}>
				<Upload /> Import list
			</Button>
			<Button onclick={() => open(null)}><Plus /> Add organization</Button>
		</div>
	</div>

	{#if data.error && !data.data}
		<LoadError error={data.error} retry={data.refresh} />
	{:else if !data.data}
		<Skeleton class="h-40 rounded-xl" />
	{:else}
		{#if data.data.unclassified.length > 0}
			<section class="flex flex-col gap-2">
				<h2 class="text-sm font-medium">Waiting to be named</h2>
				<p class="text-xs text-muted-foreground">
					Domains with visits but no name yet. They show on Usage as the bare domain.
				</p>
				<TableToolbar
					controls={unnamed}
					label="unnamed domains"
					placeholder="Search by domain"
					shown={unnamedRows.length}
					total={data.data.unclassified.length}
				/>
				<TableViewport label="Unnamed domains" class="rounded-xl bg-card">
					<table class="w-full min-w-[420px] text-sm">
						<caption class="sr-only">Unnamed domains</caption>
						<thead class="bg-muted text-xs text-muted-foreground">
							<tr>
								<SortHeader controls={unnamed} key="domain" label="Domain" />
								<SortHeader controls={unnamed} key="visits" label="Visits" align="right" />
								<th scope="col" class="w-24 px-2 py-2"><span class="sr-only">Actions</span></th>
							</tr>
						</thead>
						<tbody>
							{#each unnamedRows as row (row.domain)}
								<tr class="border-t">
									<td class="px-4 py-2 font-mono text-xs">{row.domain}</td>
									<td class="px-4 py-2 text-right tabular-nums">{whole(row.visits)}</td>
									<td class="px-2 py-1 text-right">
										<Button size="sm" variant="ghost" onclick={() => open(null, row.domain)}>
											Name it
										</Button>
									</td>
								</tr>
							{:else}
								<tr>
									<td colspan="3" class="px-4 py-6 text-center text-muted-foreground">
										Nothing matches.
									</td>
								</tr>
							{/each}
						</tbody>
					</table>
				</TableViewport>
			</section>
		{/if}

		<TableToolbar
			controls={table}
			label="organizations"
			placeholder="Search by name, domain or type"
			shown={rows.length}
			total={data.data.organizations.length}
		/>
		<TableViewport label="Organizations" class="rounded-xl bg-card">
			<table class="w-full min-w-[560px] text-sm">
				<caption class="sr-only">Organizations</caption>
				<thead class="bg-muted text-xs text-muted-foreground">
					<tr>
						<SortHeader controls={table} key="name" label="Name" />
						<SortHeader controls={table} key="domain" label="Domain" />
						<SortHeader controls={table} key="type" label="Type" />
						<SortHeader controls={table} key="updated" label="Updated" align="right" />
						<th scope="col" class="w-10 px-2 py-2"><span class="sr-only">Actions</span></th>
					</tr>
				</thead>
				<tbody>
					{#each rows as organization (organization.id)}
						<tr class="border-t">
							<td class="px-4 py-2 font-medium">{organization.name}</td>
							<td class="px-4 py-2 font-mono text-xs">{organization.domain}</td>
							<td class="px-4 py-2 text-muted-foreground">
								{ORGANIZATION_TYPES[organization.type]}
							</td>
							<td class="px-4 py-2 text-right text-muted-foreground">
								{formatDate(organization.updatedAt)}
							</td>
							<td class="px-2 py-1 text-right">
								<RowActions
									label={organization.name}
									actions={[
										{ label: 'Edit', onselect: () => open(organization) },
										{
											label: 'Remove',
											destructive: true,
											onselect: () => ((removing = organization), (confirmOpen = true))
										}
									]}
								/>
							</td>
						</tr>
					{:else}
						<tr>
							<td colspan="5" class="px-4 py-8 text-center text-muted-foreground">
								{table.narrowed
									? 'Nothing matches.'
									: 'No organizations yet. Add one, or import a researched list.'}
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
	title={editing ? `Edit ${editing.name}` : 'Add organization'}
	description={editing
		? 'The domain cannot change. Remove the organization and add it again instead.'
		: 'Past visits from this domain take the name too.'}
	submitLabel={editing ? 'Save' : 'Add organization'}
	validate={() =>
		!editing && !domain.trim().includes('.')
			? 'Enter a domain, such as osu.edu.'
			: name.trim()
				? null
				: 'Enter a name.'}
	onsubmit={async () => {
		const body = { domain: editing?.domain ?? domain.trim(), name: name.trim(), type };
		if (editing) await adminApi.updateOrganization(editing.id, body);
		else await adminApi.createOrganization(body);
		toast.success(editing ? `Saved ${body.name}` : `Named ${body.domain}`);
		data.refresh();
	}}
>
	{#if !editing}
		<Field
			id="organization-domain"
			label="Domain"
			hint="What follows the @ in its people's usernames. A subdomain such as cse.osu.edu is stored as osu.edu."
		>
			<Input
				id="organization-domain"
				bind:value={domain}
				autocomplete="off"
				spellcheck={false}
				placeholder="osu.edu"
			/>
		</Field>
	{/if}
	<Field id="organization-name" label="Name">
		<Input
			id="organization-name"
			bind:value={name}
			autocomplete="off"
			placeholder="The Ohio State University"
		/>
	</Field>
	<Field id="organization-type" label="Type">
		<Select.Root type="single" bind:value={type}>
			<Select.Trigger id="organization-type" class="w-full">
				{ORGANIZATION_TYPES[type]}
			</Select.Trigger>
			<Select.Content>
				{#each TYPES as t (t)}<Select.Item value={t} label={ORGANIZATION_TYPES[t]} />{/each}
			</Select.Content>
		</Select.Root>
	</Field>
</FormSheet>

<FormSheet
	bind:open={importOpen}
	title="Import organizations"
	description="Adds each domain, or replaces the name and type of one already listed."
	submitLabel={parsed.organizations.length ? `Import ${parsed.organizations.length}` : 'Import'}
	validate={() =>
		parsed.problems.length
			? `Line ${parsed.problems[0].line}: ${parsed.problems[0].reason}.`
			: parsed.organizations.length
				? null
				: 'Paste at least one line.'}
	onsubmit={async () => {
		const { imported } = await adminApi.importOrganizations(parsed.organizations);
		toast.success(`Imported ${imported} organizations`);
		data.refresh();
	}}
>
	<Field
		id="organization-list"
		label="List"
		hint="One per line: domain, type, name. Types: {Object.values(ORGANIZATION_TYPES).join(', ')}."
	>
		<Textarea
			id="organization-list"
			bind:value={list}
			rows={10}
			spellcheck={false}
			class="font-mono text-xs"
			placeholder={'osu.edu,academia,The Ohio State University\nornl.gov,national lab,Oak Ridge National Laboratory'}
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
	description="Its visits are kept and show as {removing?.domain} again."
	confirmLabel="Remove"
	onconfirm={async () => {
		await adminApi.deleteOrganization(removing!.id);
		toast.success(`Removed ${removing?.name}`);
		data.refresh();
	}}
/>
