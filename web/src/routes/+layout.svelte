<script lang="ts">
	import './layout.css';
	import { onMount } from 'svelte';
	import { ModeWatcher } from 'mode-watcher';
	import { Toaster } from '#lib/components/ui/sonner/index.ts';
	import * as Tooltip from '#lib/components/ui/tooltip/index.ts';
	import AppHeader from '#lib/components/app-header.svelte';
	import { api } from '#lib/api/client.ts';
	import { auth } from '#lib/auth.svelte.ts';
	import { loadCatalog, type Catalog } from '#lib/data/catalog.ts';

	let { children } = $props();

	let catalog = $state<Catalog | null>(null);

	onMount(() => {
		auth.initialize();
		loadCatalog()
			.then((loaded) => (catalog = loaded))
			// Each page reports its own load failure where the content would be; the header's
			// picker simply stays empty rather than showing a second copy of the same error.
			.catch(() => {});

		// Count this visit to the dashboard, once per page load. The wait gives TapisUI time to
		// hand over the user's token, so a signed-in viewer is counted as one. Signed out, it is an
		// anonymous visit to a public page. A refusal, such as 'insights' not being listed yet, is
		// nobody's concern here.
		const timer = setTimeout(() => {
			api('/visits', { method: 'POST', body: { service: 'insights' } }).catch(() => {});
		}, 2000);
		return () => clearTimeout(timer);
	});
</script>

<ModeWatcher />
<Toaster richColors position="bottom-right" />
<Tooltip.Provider delayDuration={200}>
	<div class="flex min-h-dvh flex-col">
		<AppHeader {catalog} />
		<main
			class="mx-auto w-full max-w-7xl min-w-0 flex-1 px-4 py-6 [overflow-wrap:anywhere] sm:px-6"
		>
			{@render children()}
		</main>
		<footer class="border-t text-muted-foreground">
			<div
				class="mx-auto grid max-w-7xl gap-6 px-4 py-6 text-xs leading-relaxed sm:grid-cols-2 sm:px-6"
			>
				<p>
					<span class="font-medium text-foreground">About these figures.</span>
					Each number is a reading taken on the resource's own collection schedule, usually weekly, not
					a live counter. Windowed metrics say which window they cover; totals add up each resource's
					newest reading.
				</p>
				<p>
					<span class="font-medium text-foreground">Acknowledgment.</span>
					National Science Foundation (NSF) funded AI institute for Intelligent Cyberinfrastructure with
					Computational Learning in the Environment (ICICLE) (OAC 2112606).
				</p>
			</div>
		</footer>
	</div>
</Tooltip.Provider>
