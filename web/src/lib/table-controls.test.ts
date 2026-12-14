import { describe, expect, it } from 'vitest';
import { applyTable, compareValues, type TableOptions } from './table-controls.svelte.ts';

interface Row {
	name: string;
	kind: string;
	count: number | null;
	added?: string;
}

const rows: Row[] = [
	{ name: 'Patra', kind: 'model', count: 3, added: '2026-03-01' },
	{ name: 'harvest', kind: 'repository', count: null, added: '2026-01-15' },
	{ name: 'Item 10', kind: 'model', count: 12 },
	{ name: 'Item 9', kind: 'repository', count: 7, added: '2026-02-10' }
];

const options: TableOptions<Row> = {
	search: (r) => `${r.name} ${r.kind}`,
	columns: {
		name: { value: (r) => r.name },
		count: { value: (r) => r.count, firstDirection: 'desc' },
		added: { value: (r) => (r.added ? new Date(r.added) : null) }
	},
	defaultSort: { key: 'name', direction: 'asc' },
	filters: [
		{
			key: 'kind',
			label: 'Kind',
			allLabel: 'Every kind',
			options: [],
			value: (r) => r.kind
		}
	]
};

const names = (list: Row[]) => list.map((r) => r.name);

describe('applyTable', () => {
	it('sorts by the default column, numbers inside text included, case ignored', () => {
		expect(names(applyTable(rows, options, { query: '', sort: null, filters: {} }))).toEqual([
			'harvest',
			'Item 9',
			'Item 10',
			'Patra'
		]);
	});

	it('needs every word of the query, in any column', () => {
		const state = { query: 'item  REPOSITORY', sort: null, filters: {} };
		expect(names(applyTable(rows, options, state))).toEqual(['Item 9']);
	});

	it('narrows to the chosen filter value and ignores an empty one', () => {
		expect(
			names(applyTable(rows, options, { query: '', sort: null, filters: { kind: 'model' } }))
		).toEqual(['Item 10', 'Patra']);
		expect(
			applyTable(rows, options, { query: '', sort: null, filters: { kind: '' } })
		).toHaveLength(4);
	});

	it('puts missing values last in both directions', () => {
		const desc = { query: '', sort: { key: 'count', direction: 'desc' as const }, filters: {} };
		const asc = { query: '', sort: { key: 'count', direction: 'asc' as const }, filters: {} };
		expect(names(applyTable(rows, options, desc))).toEqual([
			'Item 10',
			'Item 9',
			'Patra',
			'harvest'
		]);
		expect(names(applyTable(rows, options, asc))).toEqual([
			'Patra',
			'Item 9',
			'Item 10',
			'harvest'
		]);
	});

	it('sorts dates by time and leaves the input alone', () => {
		const copy = [...rows];
		const state = { query: '', sort: { key: 'added', direction: 'asc' as const }, filters: {} };
		expect(names(applyTable(rows, options, state))).toEqual([
			'harvest',
			'Item 9',
			'Patra',
			'Item 10'
		]);
		expect(rows).toEqual(copy);
	});
});

describe('compareValues', () => {
	it('compares numbers as numbers', () => {
		expect(compareValues(9, 10)).toBeLessThan(0);
		expect(compareValues('9', '10')).toBeLessThan(0);
	});
});
