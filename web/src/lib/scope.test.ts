import { describe, expect, it, vi } from 'vitest';

// scope.svelte.ts reads the page and navigates; rangeDays needs neither.
vi.mock('$app/navigation', () => ({ goto: vi.fn() }));
vi.mock('$app/state', () => ({ page: { url: new URL('http://localhost/') } }));

const { ALL_TIME_FROM, MAX_SPAN_DAYS, rangeDays } = await import('./scope.svelte.ts');

const NOON = Date.parse('2026-12-14T12:00:00Z');

describe('rangeDays', () => {
	it('counts rolling ranges back from today, today included', () => {
		expect(rangeDays('30d', NOON)).toEqual({ from: '2026-11-15', to: '2026-12-14' });
		expect(rangeDays('1y', NOON)).toEqual({ from: '2025-12-15', to: '2026-12-14' });
	});

	it('starts year to date on 1 January, even on 1 January', () => {
		expect(rangeDays('ytd', NOON)).toEqual({ from: '2026-01-01', to: '2026-12-14' });
		const newYear = Date.parse('2027-01-01T08:00:00Z');
		expect(rangeDays('ytd', newYear)).toEqual({ from: '2027-01-01', to: '2027-01-01' });
	});

	it('starts all time at ICICLE, clamped to the widest span the API takes', () => {
		expect(rangeDays('all', NOON).from).toBe(ALL_TIME_FROM);
		const later = Date.parse('2035-06-01T00:00:00Z');
		const { from, to } = rangeDays('all', later);
		expect((Date.parse(to) - Date.parse(from)) / 86_400_000 + 1).toBe(MAX_SPAN_DAYS);
	});
});
