import type { PortalServiceImportEntry } from '#lib/admin/api.ts';

/** The same shape the server accepts: lowercase words of letters and digits, joined by hyphens. */
export const PORTAL_ID = /^[a-z0-9]+(-[a-z0-9]+)*$/;

/** Longest service name the server stores, counted in code points as PostgreSQL counts it. */
export const MAX_NAME_LENGTH = 200;

const PUBLIC = new Set(['public', 'yes', 'true']);
const PRIVATE = new Set(['private', 'no', 'false']);

/**
 * A header's first field: "portal id", "Portal ID", "portal_id", "PortalID". Not `portal-id`,
 * which is a valid id; and not any word starting with "portal", which once swallowed a real
 * first line such as `portal-home`.
 */
const HEADER = /^portal[\s_]?id$/i;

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
 * whose first field is `portal id` is taken as a header, and blank lines are skipped. Resource
 * links are not part of the list; set them afterwards with Edit.
 *
 * `lines[i]` is the line `services[i]` came from, so the server's "Entry N" can be shown as the
 * line the administrator sees.
 */
export function parsePortalServiceList(text: string): {
	services: PortalServiceImportEntry[];
	lines: number[];
	problems: ListProblem[];
} {
	const services: PortalServiceImportEntry[] = [];
	const lines: number[] = [];
	const problems: ListProblem[] = [];
	const seen = new Map<string, number>();

	text.split(/\r?\n/).forEach((raw, index) => {
		const line = raw.trim();
		const number = index + 1;
		if (!line) return;

		// Only the first two commas separate fields; the rest belong to the name.
		const [rawID = '', rawVisibility = '', ...rest] = line.split(',');
		const portalID = rawID.trim();
		const visibility = rawVisibility.trim().toLowerCase();
		const name = rest.join(',').trim();

		if (index === 0 && HEADER.test(portalID)) return;
		if (!PORTAL_ID.test(portalID) || portalID.length > 64) {
			problems.push({ line: number, reason: `"${portalID}" is not a portal id` });
		} else if (!PUBLIC.has(visibility) && !PRIVATE.has(visibility)) {
			problems.push({ line: number, reason: `"${rawVisibility.trim()}" is not public or private` });
		} else if (!name) {
			problems.push({ line: number, reason: 'the name is missing' });
		} else if ([...name].length > MAX_NAME_LENGTH) {
			// Spread counts code points, as the server and PostgreSQL do; `length` counts UTF-16 units.
			problems.push({ line: number, reason: `the name is over ${MAX_NAME_LENGTH} characters` });
		} else if (seen.has(portalID)) {
			problems.push({
				line: number,
				reason: `"${portalID}" is also on line ${seen.get(portalID)}`
			});
		} else {
			seen.set(portalID, number);
			services.push({ portalID, name, isPublic: PUBLIC.has(visibility) });
			lines.push(number);
		}
	});

	return { services, lines, problems };
}

/**
 * Rewrites the server's "Entry N: …" as "Line L: …", using the lines the entries came from.
 * Any other message is returned unchanged.
 */
export function entryToLine(message: string, lines: number[]): string {
	return message.replace(/^Entry (\d+):/, (whole, entry: string) => {
		const line = lines[Number(entry) - 1];
		return line ? `Line ${line}:` : whole;
	});
}
