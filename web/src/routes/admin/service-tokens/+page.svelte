<script lang="ts">
	import TableViewport from '#lib/components/table-viewport.svelte';
	import { toast } from 'svelte-sonner';
	import { Copy, KeyRound, Plus } from '@lucide/svelte';
	import { Button } from '#lib/components/ui/button/index.ts';
	import { Input } from '#lib/components/ui/input/index.ts';
	import * as Dialog from '#lib/components/ui/dialog/index.ts';
	import { Skeleton } from '#lib/components/ui/skeleton/index.ts';
	import ConfirmAction from '#lib/components/admin/confirm-action.svelte';
	import Field from '#lib/components/admin/field.svelte';
	import FormSheet from '#lib/components/admin/form-sheet.svelte';
	import ResourcePicker from '#lib/components/admin/resource-picker.svelte';
	import RowActions from '#lib/components/admin/row-actions.svelte';
	import SortHeader from '#lib/components/admin/sort-header.svelte';
	import TableToolbar from '#lib/components/admin/table-toolbar.svelte';
	import LoadError from '#lib/components/load-error.svelte';
	import { adminApi } from '#lib/admin/api.ts';
	import type { ServiceToken, ServiceTokenMinted } from '#lib/api/types.ts';
	import { formatDate, formatRelative } from '#lib/format.ts';
	import { query } from '#lib/query.svelte.ts';
	import { TableControls } from '#lib/table-controls.svelte.ts';

	/**
	 * Webhook tokens that let a deployed ICICLE service post data, and nothing else.
	 *
	 * A metrics token names one resource of kind "service" inside its signature. The sign-ins token
	 * names none: Tapis posts the portal's daily sign-in counts with it. The token string exists
	 * once, in the mint response; the server stores only its ID, so it is shown here a single time.
	 */
	const data = query(async () => {
		const [tokens, resources] = await Promise.all([adminApi.serviceTokens(), adminApi.resources()]);
		const names = new Map(resources.map((r) => [r.id?.toLowerCase() ?? '', r.name ?? '']));
		return {
			tokens,
			services: resources.filter((r) => r.type === 'service'),
			names,
			signInsActive: tokens.some(
				(t) =>
					t.purpose === 'logins' &&
					!t.revokedAt &&
					!!t.expiresAt &&
					Date.parse(t.expiresAt) > Date.now()
			)
		};
	});

	const tokenStatus = (token: ServiceToken): 'revoked' | 'expired' | 'active' =>
		token.revokedAt
			? 'revoked'
			: token.expiresAt && Date.parse(token.expiresAt) < Date.now()
				? 'expired'
				: 'active';

	const STATUS_RANK = { active: 0, expired: 1, revoked: 2 } as const;
	const serviceName = (t: ServiceToken) =>
		t.purpose === 'logins' ? 'Sign-ins' : data.data?.names.get(t.resourceID?.toLowerCase() ?? '');
	const table = new TableControls<ServiceToken>({
		search: (t) => `${t.label} ${serviceName(t)} ${tokenStatus(t)}`,
		columns: {
			label: { value: (t) => t.label },
			service: { value: (t) => serviceName(t) },
			status: { value: (t) => tokenStatus(t) },
			expires: { value: (t) => (t.expiresAt ? new Date(t.expiresAt) : null) },
			attention: {
				value: (t) =>
					STATUS_RANK[tokenStatus(t)] * 1e14 + (t.expiresAt ? Date.parse(t.expiresAt) : 0)
			}
		},
		// Active tokens that run out soonest are the ones that need attention, so they lead; expired
		// and revoked ones, whose dates are earliest, follow instead of crowding the top.
		defaultSort: { key: 'attention', direction: 'asc' },
		get filters() {
			const services = [
				...new Set((data.data?.tokens ?? []).map(serviceName).filter((n): n is string => !!n))
			].sort((a, b) => a.localeCompare(b));
			return [
				{
					key: 'status',
					label: 'Status',
					allLabel: 'Every status',
					options: [
						{ value: 'active', label: 'Active' },
						{ value: 'expired', label: 'Expired' },
						{ value: 'revoked', label: 'Revoked' }
					],
					value: tokenStatus
				},
				{
					key: 'service',
					label: 'Service',
					allLabel: 'Every service',
					options: services.map((n) => ({ value: n, label: n })),
					value: (t: ServiceToken) => serviceName(t)
				}
			];
		}
	});
	const rows = $derived(table.apply(data.data?.tokens ?? []));

	let minting = $state(false);
	let purpose = $state<'metrics' | 'logins'>('metrics');
	let resourceID = $state('');
	let label = $state('');
	let days = $state('90');
	let minted = $state<ServiceTokenMinted | null>(null);

	let revoking = $state<ServiceToken | null>(null);
	let revokeOpen = $state(false);
	let rotateOpen = $state(false);

	async function copy(text: string) {
		try {
			await navigator.clipboard.writeText(text);
			toast.success('Copied');
		} catch {
			toast.error('Copy failed. Select the token and copy it by hand.');
		}
	}
</script>

<div class="flex flex-col gap-5">
	<div class="flex flex-wrap items-end justify-between gap-3">
		<div>
			<h1 class="text-xl font-semibold tracking-tight">Service tokens</h1>
			<p class="max-w-2xl text-sm text-muted-foreground">
				Let a deployed service post metrics for its own resource, or Tapis post the portal's daily
				sign-ins. Tokens expire; revoking one takes effect on the next request.
			</p>
		</div>
		<div class="flex flex-wrap gap-2">
			<Button variant="outline" onclick={() => (rotateOpen = true)}>
				<KeyRound /> Rotate signing key
			</Button>
			<Button
				variant="outline"
				onclick={() => (
					(purpose = 'logins'),
					(resourceID = ''),
					(label = ''),
					(days = '90'),
					(minting = true)
				)}
				disabled={!data.data}
			>
				<Plus /> Issue sign-ins token
			</Button>
			<Button
				onclick={() => (
					(purpose = 'metrics'),
					(resourceID = data.data?.services[0]?.id ?? ''),
					(label = ''),
					(days = '90'),
					(minting = true)
				)}
				disabled={!data.data?.services.length}
			>
				<Plus /> Issue token
			</Button>
		</div>
	</div>

	{#if data.error && !data.data}
		<LoadError error={data.error} retry={data.refresh} />
	{:else if !data.data}
		<Skeleton class="h-48 rounded-xl" />
	{:else}
		{#if data.data.services.length === 0}
			<p class="rounded-xl border bg-card px-4 py-3 text-sm text-muted-foreground">
				No resources of kind “service” are registered, so only the sign-ins token can be issued. Add
				a service under Resources to issue it a token.
			</p>
		{/if}
		<p class="text-sm text-muted-foreground">
			{#if data.data.signInsActive}
				Tapis can post the portal's daily sign-ins: an active sign-ins token exists.
			{:else}
				No active sign-ins token. Issue one and give it to Tapis to start receiving daily sign-ins.
			{/if}
		</p>
		<TableToolbar
			controls={table}
			label="service tokens"
			placeholder="Search by label or service"
			shown={rows.length}
			total={data.data.tokens.length}
		/>
		<TableViewport label="Issued service tokens" class="rounded-xl bg-card">
			<table class="w-full min-w-[600px] text-sm">
				<caption class="sr-only">Issued service tokens</caption>
				<thead class="bg-muted text-xs text-muted-foreground">
					<tr>
						<SortHeader controls={table} key="label" label="Label" />
						<SortHeader controls={table} key="service" label="Service" />
						<SortHeader controls={table} key="status" label="Status" />
						<SortHeader controls={table} key="expires" label="Expires" align="right" />
						<th scope="col" class="w-10 px-2 py-2"><span class="sr-only">Actions</span></th>
					</tr>
				</thead>
				<tbody>
					{#each rows as token (token.id)}
						{@const s = tokenStatus(token)}
						<tr class="border-t">
							<td class="max-w-64 truncate px-4 py-2 font-medium" title={token.label}>
								{token.label}
							</td>
							<td
								class="max-w-64 truncate px-4 py-2 text-muted-foreground"
								title={serviceName(token)}
							>
								{serviceName(token) ?? 'Unknown'}
							</td>
							<td class="px-4 py-2">
								<span
									class="text-xs font-medium {s === 'active'
										? 'text-gain'
										: 'text-muted-foreground'}"
								>
									{s === 'active'
										? 'Active'
										: s === 'revoked'
											? `Revoked ${formatRelative(token.revokedAt)}`
											: 'Expired'}
								</span>
							</td>
							<td
								class="px-4 py-2 text-right text-muted-foreground"
								title={formatDate(token.expiresAt)}
							>
								{formatRelative(token.expiresAt)}
							</td>
							<td class="px-2 py-1 text-right">
								<RowActions
									label={token.label ?? 'token'}
									actions={[
										{
											label: 'Revoke token',
											destructive: true,
											blockedBecause: s !== 'active' ? 'Already inactive' : null,
											onselect: () => ((revoking = token), (revokeOpen = true))
										}
									]}
								/>
							</td>
						</tr>
					{:else}
						<tr>
							<td colspan="5" class="px-4 py-10 text-center text-muted-foreground">
								{table.narrowed ? 'Nothing matches.' : 'No tokens issued yet.'}
							</td>
						</tr>
					{/each}
				</tbody>
			</table>
		</TableViewport>
	{/if}
</div>

<FormSheet
	bind:open={minting}
	title={purpose === 'logins' ? 'Issue sign-ins token' : 'Issue service token'}
	description={purpose === 'logins'
		? 'Tapis posts the portal’s daily sign-ins with it. It belongs to no resource. Issuing one revokes the previous sign-ins token. It is shown once, after issuing.'
		: 'The token is shown once, after issuing. Store it in the service’s own secret store.'}
	submitLabel="Issue token"
	validate={() => {
		if (purpose === 'metrics' && !resourceID) return 'Choose the service this token reports for.';
		if (!label.trim()) return 'Enter a label that says where the token is deployed.';
		const n = Number(days);
		if (!Number.isInteger(n) || n < 1 || n > 365) return 'Lifetime must be 1 to 365 days.';
		return null;
	}}
	onsubmit={async () => {
		minted = await adminApi.mintServiceToken(
			purpose === 'logins'
				? { purpose, label: label.trim(), expiresInDays: Number(days) }
				: { purpose, resourceID, label: label.trim(), expiresInDays: Number(days) }
		);
		data.refresh();
	}}
>
	{#if purpose === 'metrics'}
		<Field id="token-resource" label="Service">
			<ResourcePicker
				id="token-resource"
				resources={data.data?.services ?? []}
				bind:value={resourceID}
			/>
		</Field>
	{/if}
	<Field
		id="token-label"
		label="Deployment label"
		hint="Where the token lives, such as “prod pod” or “staging”."
	>
		<Input id="token-label" bind:value={label} autocomplete="off" />
	</Field>
	<Field id="token-days" label="Lifetime in days" hint="1 to 365. The default is 90.">
		<Input id="token-days" type="number" min="1" max="365" step="1" bind:value={days} />
	</Field>
</FormSheet>

<Dialog.Root open={!!minted} onOpenChange={(open) => !open && (minted = null)}>
	<Dialog.Content class="sm:max-w-lg">
		<Dialog.Header>
			<Dialog.Title>Token issued</Dialog.Title>
			<Dialog.Description>
				Copy it now. It can't be shown again; if it's lost, revoke it and issue another.
			</Dialog.Description>
		</Dialog.Header>
		{#if minted}
			<div class="flex flex-col gap-3 text-sm">
				<div class="flex items-start gap-2">
					<code
						class="max-h-48 min-w-0 flex-1 overflow-auto rounded-md border bg-muted px-3 py-2 font-mono text-xs break-all"
					>
						{minted.token}
					</code>
					<Button
						variant="outline"
						size="icon"
						onclick={() => copy(minted!.token)}
						aria-label="Copy token"
					>
						<Copy />
					</Button>
				</div>
				<p class="text-muted-foreground">
					{minted.serviceToken.purpose === 'logins'
						? 'Tapis posts each day’s sign-ins to'
						: 'The service posts readings to'}
					<code class="font-mono text-xs">{minted.endpoint}</code>
					with
					<code class="font-mono text-xs">Authorization: Bearer &lt;token&gt;</code>.
				</p>
			</div>
		{/if}
		<Dialog.Footer><Button onclick={() => (minted = null)}>Done</Button></Dialog.Footer>
	</Dialog.Content>
</Dialog.Root>

<ConfirmAction
	bind:open={revokeOpen}
	title="Revoke “{revoking?.label}”?"
	description="The service using it starts getting 401s on its next request. This can't be undone; issue a new token to restore access."
	confirmLabel="Revoke token"
	onconfirm={async () => {
		await adminApi.revokeServiceToken(revoking!.id!);
		toast.success('Token revoked');
		data.refresh();
	}}
/>

<ConfirmAction
	bind:open={rotateOpen}
	title="Rotate the signing key?"
	description="New tokens are signed with a new key. Existing tokens keep working, because the old key stays in the keyset to verify them until they expire."
	confirmLabel="Rotate key"
	onconfirm={async () => {
		const result = await adminApi.rotateSigningKey();
		toast.success(result.message);
	}}
/>
