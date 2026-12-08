import { describe, expect, it } from 'vitest';
import { entryToLine, parsePortalServiceList } from './portal-services.ts';

describe('parsePortalServiceList', () => {
	it('reads id, visibility and a name that contains commas', () => {
		const { services, problems } = parsePortalServiceList(
			'portal id,public,name\ninsights, public, Insights\n\nsmart-labeler,private,Smart Labeling, Object Detection\nfeast,No,FEAST'
		);
		expect(problems).toEqual([]);
		expect(services).toEqual([
			{ portalID: 'insights', isPublic: true, name: 'Insights' },
			{ portalID: 'smart-labeler', isPublic: false, name: 'Smart Labeling, Object Detection' },
			{ portalID: 'feast', isPublic: false, name: 'FEAST' }
		]);
	});

	it('reports each bad line by number and keeps the good ones', () => {
		const { services, problems } = parsePortalServiceList(
			'Smart-Labeler,private,X\nfeast,hidden,FEAST\npatra,public,\nharvest,private,Harvest'
		);
		expect(services.map((s) => s.portalID)).toEqual(['harvest']);
		expect(problems.map((p) => p.line)).toEqual([1, 2, 3]);
	});

	it('keeps a real first line whose id starts with "portal"', () => {
		const { services, problems } = parsePortalServiceList(
			'portal-home,public,Portal Home\r\ninsights,public,Insights'
		);
		expect(problems).toEqual([]);
		expect(services.map((s) => s.portalID)).toEqual(['portal-home', 'insights']);
	});

	it.each(['Portal ID,Visibility,Name', 'portal_id,public,name', 'PortalID,x,y'])(
		'skips the header %s',
		(header) => {
			const { services, problems } = parsePortalServiceList(`${header}\nfeast,no,FEAST`);
			expect(problems).toEqual([]);
			expect(services.map((s) => s.portalID)).toEqual(['feast']);
		}
	);

	it('reports a repeated id and a name over 200 code points', () => {
		const accented = 'e\u0301'.repeat(150);
		const { services, problems } = parsePortalServiceList(
			`feast,no,FEAST\nfeast,no,Again\npatra,no,${accented}`
		);
		expect(services.map((s) => s.portalID)).toEqual(['feast']);
		expect(problems).toEqual([
			{ line: 2, reason: '"feast" is also on line 1' },
			{ line: 3, reason: 'the name is over 200 characters' }
		]);
	});

	it("maps the server's entry numbers to the pasted lines", () => {
		const { lines } = parsePortalServiceList(
			'portal id,public,name\n\nfeast,no,FEAST\npatra,no,Patra'
		);
		expect(lines).toEqual([3, 4]);
		expect(entryToLine("Entry 2: 'name' must be at most 200 characters.", lines)).toBe(
			"Line 4: 'name' must be at most 200 characters."
		);
		expect(entryToLine('Import at most 500 services at a time.', lines)).toBe(
			'Import at most 500 services at a time.'
		);
	});
});
