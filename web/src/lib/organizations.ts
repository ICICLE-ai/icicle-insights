import type { OrganizationType, OrganizationWrite } from '#lib/api/types.ts';

/** Display names for each organization type, in the order the admin form offers them. */
export const ORGANIZATION_TYPES: Record<OrganizationType, string> = {
	academia: 'Academia',
	national_lab: 'National lab',
	industry: 'Industry',
	government: 'Government',
	nonprofit: 'Nonprofit',
	other: 'Other'
};

/** Labels for a breakdown row's `kind`: a type, or how the row came to have none. */
const KIND_LABELS: Record<string, string> = {
	...ORGANIZATION_TYPES,
	unclassified: 'Not classified yet',
	tacc: 'TACC account',
	personal: 'Personal email',
	grouped: 'Several, merged'
};

export const visitKindLabel = (kind: string): string => KIND_LABELS[kind] ?? kind;

const isType = (value: string): value is OrganizationType => value in ORGANIZATION_TYPES;

/** One rejected line of a pasted list, with what is wrong with it. */
export interface ListProblem {
	line: number;
	reason: string;
}

/**
 * Reads a pasted list of organizations, one per line: `domain,type,name`.
 *
 * Name is last so it may itself contain commas, as "University of California, San Diego" does.
 * Types accept their label or value in any case, so "National lab" and "national_lab" both work.
 * A first line starting with `domain` is taken as a header. Blank lines are skipped. The server
 * checks each domain again; this only catches what can be fixed before sending.
 */
export function parseOrganizationList(text: string): {
	organizations: OrganizationWrite[];
	problems: ListProblem[];
} {
	const organizations: OrganizationWrite[] = [];
	const problems: ListProblem[] = [];
	const byLabel = new Map(
		Object.entries(ORGANIZATION_TYPES).map(([value, label]) => [label.toLowerCase(), value])
	);

	text.split(/\r?\n/).forEach((raw, index) => {
		const line = raw.trim();
		if (!line || (index === 0 && /^domain\s*,/i.test(line))) return;

		// Only the first two commas separate fields; the rest belong to the name.
		const [rawDomain = '', rawType = '', ...rest] = line.split(',');
		const domain = rawDomain.trim();
		const type = rawType.trim();
		const name = rest.join(',').trim();
		const typed = type.toLowerCase();
		const value = byLabel.get(typed) ?? typed.replace(/\s+/g, '_');

		if (!domain.includes('.')) {
			problems.push({ line: index + 1, reason: `"${domain}" is not a domain` });
		} else if (!isType(value)) {
			problems.push({ line: index + 1, reason: `"${type}" is not a type` });
		} else if (!name) {
			problems.push({ line: index + 1, reason: 'the name is missing' });
		} else {
			organizations.push({ domain: domain.toLowerCase(), type: value, name });
		}
	});

	return { organizations, problems };
}
