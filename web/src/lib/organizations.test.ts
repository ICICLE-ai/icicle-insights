import { describe, expect, it } from 'vitest';
import { parseOrganizationList, visitKindLabel } from './organizations.ts';

describe('parseOrganizationList', () => {
	it('reads domain, type and a name that contains commas', () => {
		const { organizations, problems } = parseOrganizationList(
			'domain,type,name\nUCSD.edu, academia, University of California, San Diego\n\nornl.gov,National lab,Oak Ridge'
		);
		expect(problems).toEqual([]);
		expect(organizations).toEqual([
			{ domain: 'ucsd.edu', type: 'academia', name: 'University of California, San Diego' },
			{ domain: 'ornl.gov', type: 'national_lab', name: 'Oak Ridge' }
		]);
	});

	it('reports each bad line by number and keeps the good ones', () => {
		const { organizations, problems } = parseOrganizationList(
			'osu,academia,OSU\nosu.edu,college,OSU\nosu.edu,academia,\nanl.gov,national_lab,Argonne'
		);
		expect(organizations.map((o) => o.domain)).toEqual(['anl.gov']);
		expect(problems.map((p) => p.line)).toEqual([1, 2, 3]);
	});
});

describe('visitKindLabel', () => {
	it('names types and the kinds that have none', () => {
		expect(visitKindLabel('national_lab')).toBe('National lab');
		expect(visitKindLabel('tacc')).toBe('TACC account');
		expect(visitKindLabel('grouped')).toBe('Several, merged');
	});
});
