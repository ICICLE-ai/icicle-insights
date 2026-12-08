import { redirect } from '@sveltejs/kit';

/**
 * The Provenance page was removed: it listed a handful of Patra and Hugging Face pairs that the
 * Models cards and each resource's **Also registered as** row already show. Old links land on
 * Models, where those pairs are.
 */
export const load = () => {
	redirect(308, '/models');
};
