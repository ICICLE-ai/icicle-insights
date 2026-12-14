import { describe, expect, it } from 'vitest';
import { TableControls } from './table-controls.svelte.ts';

const controls = () =>
	new TableControls<{ name: string; added: string }>({
		search: (r) => r.name,
		columns: {
			name: { value: (r) => r.name },
			added: { value: (r) => new Date(r.added), firstDirection: 'desc' }
		},
		defaultSort: { key: 'name', direction: 'asc' }
	});

describe('TableControls', () => {
	it('reports the default sort until a header is clicked', () => {
		const table = controls();
		expect(table.directionOf('name')).toBe('asc');
		expect(table.directionOf('added')).toBeNull();
	});

	it('sorts a new column its own first way, then flips it', () => {
		const table = controls();
		table.toggle('added');
		expect(table.directionOf('added')).toBe('desc');
		expect(table.directionOf('name')).toBeNull();
		table.toggle('added');
		expect(table.directionOf('added')).toBe('asc');
		table.toggle('name');
		expect(table.directionOf('name')).toBe('asc');
	});

	it('counts as narrowed only for a real query or a chosen filter, and clear keeps the sort', () => {
		const table = controls();
		table.query = '   ';
		expect(table.narrowed).toBe(false);
		table.setFilter('kind', 'model');
		expect(table.narrowed).toBe(true);
		table.toggle('added');
		table.clear();
		expect(table.narrowed).toBe(false);
		expect(table.directionOf('added')).toBe('desc');
	});
});
