import { describe, expect, it } from 'vitest';
import { parsePortalServiceList } from './portal-services.ts';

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
});
