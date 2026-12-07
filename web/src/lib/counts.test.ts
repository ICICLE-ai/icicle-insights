import { describe, expect, it } from 'vitest';
import { countsIn } from './counts.ts';

// 2026-11-29 is a Sunday, so the first two days fall in different ISO weeks.
const daily = [
	{ t: '2026-11-29', v: 2 },
	{ t: '2026-11-30', v: 3 },
	{ t: '2026-12-01', v: 5 },
	{ t: '2026-12-02', v: 0 }
];

describe('countsIn', () => {
	it('keeps daily counts as they are', () => {
		expect(countsIn('day', daily)).toEqual(daily);
	});

	it('runs a total that ends on the range sum', () => {
		expect(countsIn('total', daily).map((p) => p.v)).toEqual([2, 5, 10, 10]);
	});

	it('sums each ISO week, dated on its Monday', () => {
		expect(countsIn('week', daily)).toEqual([
			{ t: '2026-11-23', v: 2 },
			{ t: '2026-11-30', v: 8 }
		]);
	});

	it('sums each month, dated on its first day', () => {
		expect(countsIn('month', daily)).toEqual([
			{ t: '2026-11-01', v: 5 },
			{ t: '2026-12-01', v: 5 }
		]);
	});
});
