import { redirect } from '@sveltejs/kit';
import type { PageLoad } from './$types';

/**
 * The Provenance page was removed: it listed a handful of Patra and Hugging Face pairs that the
 * Models cards and each resource's **Also registered as** row already show. Old links land on
 * Models, where those pairs are, with their platform and range kept.
 */
export const load: PageLoad = ({ url }) => {
	redirect(308, `/models${url.search}`);
};
