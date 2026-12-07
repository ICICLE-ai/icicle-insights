import { describe, expect, it } from 'vitest';
import { scaleLinear, scaleUtc } from 'd3-scale';
import { countTicks, dayTicks } from './chart-ticks.ts';

describe('countTicks', () => {
	it('drops fractional ticks over a small range', () => {
		expect(countTicks(4)(scaleLinear().domain([0, 1]))).toEqual([0, 1]);
	});

	it('keeps every tick over a wide range', () => {
		expect(countTicks(4)(scaleLinear().domain([0, 400]))).toEqual([0, 100, 200, 300, 400]);
	});
});

describe('dayTicks', () => {
	const day = (d: string) => new Date(`${d}T00:00:00Z`);

	it('keeps one tick per day over two days', () => {
		const ticks = dayTicks(6)(scaleUtc().domain([day('2026-09-21'), day('2026-09-22')]));
		expect(ticks).toEqual([day('2026-09-21'), day('2026-09-22')]);
	});

	it('gives a single-day domain its one tick', () => {
		const ticks = dayTicks(6)(scaleUtc().domain([day('2026-09-21'), day('2026-09-21')]));
		expect(ticks).toEqual([day('2026-09-21')]);
	});
});
