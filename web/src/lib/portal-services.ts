import type { PortalServiceWrite } from '#lib/admin/api.ts';

/** The same shape the server accepts: lowercase words of letters and digits, joined by hyphens. */
export const PORTAL_ID = /^[a-z0-9]+(-[a-z0-9]+)*$/;

const PUBLIC = new Set(['public', 'yes', 'true']);
const PRIVATE = new Set(['private', 'no', 'false']);

/** One rejected line of a pasted list, with what is wrong with it. */
export interface ListProblem {
	line: number;
	reason: string;
}

/**
 * Reads a pasted list of portal services, one per line: `portal-id,public,name`.
 *
 * The middle field says whether signed-out visitors can open the page: `public` or `private`
 * (`yes`/`no` and `true`/`false` work too). Name is last so it may contain commas. A first line
 * starting with `portal` is taken as a header, and blank lines are skipped. Resource links are
 * not part of the list; set them afterwards with Edit.
 */
export function parsePortalServiceList(text: string): {
	services: PortalServiceWrite[];
	problems: ListProblem[];
} {
	const services: PortalServiceWrite[] = [];
	const problems: ListProblem[] = [];

	text.split(/\r?\n/).forEach((raw, index) => {
		const line = raw.trim();
		if (!line || (index === 0 && /^portal/i.test(line))) return;

		// Only the first two commas separate fields; the rest belong to the name.
		const [rawID = '', rawVisibility = '', ...rest] = line.split(',');
		const portalID = rawID.trim();
		const visibility = rawVisibility.trim().toLowerCase();
		const name = rest.join(',').trim();

		if (!PORTAL_ID.test(portalID) || portalID.length > 64) {
			problems.push({ line: index + 1, reason: `"${portalID}" is not a portal id` });
		} else if (!PUBLIC.has(visibility) && !PRIVATE.has(visibility)) {
			problems.push({
				line: index + 1,
				reason: `"${rawVisibility.trim()}" is not public or private`
			});
		} else if (!name) {
			problems.push({ line: index + 1, reason: 'the name is missing' });
		} else {
			services.push({ portalID, name, isPublic: PUBLIC.has(visibility) });
		}
	});

	return { services, problems };
}
