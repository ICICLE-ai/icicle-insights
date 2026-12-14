/** A value a column sorts by. Missing values always sort last, whichever way the column runs. */
export type SortValue = string | number | Date | null | undefined;

export type SortDirection = 'asc' | 'desc';

/** One sortable column: how to read its value, and which way a first click sorts it. */
export interface SortColumn<T> {
	value: (row: T) => SortValue;
	/** Text reads best A to Z; counts and dates read best newest or largest first. */
	firstDirection?: SortDirection;
}

/** A dropdown that narrows the rows to one value, such as a platform or a type. */
export interface TableFilter<T> {
	key: string;
	label: string;
	/** What the dropdown shows when nothing is chosen, such as "All platforms". */
	allLabel: string;
	options: { value: string; label: string }[];
	value: (row: T) => string | null | undefined;
}

export interface TableOptions<T> {
	/** The text a search matches against. Join every column a person might type. */
	search: (row: T) => string;
	columns: Record<string, SortColumn<T>>;
	/** The order before anyone clicks a header. */
	defaultSort?: { key: string; direction: SortDirection };
	filters?: TableFilter<T>[];
}

export interface TableState {
	query: string;
	sort: { key: string; direction: SortDirection } | null;
	filters: Record<string, string>;
}

function comparable(value: SortValue): string | number | null {
	if (value === null || value === undefined || value === '') return null;
	if (value instanceof Date) return Number.isNaN(value.getTime()) ? null : value.getTime();
	return value;
}

// Built once: `localeCompare` with options builds a collator on every call, which made sorting
// the ~2,300 organizations take tens of milliseconds a keystroke.
const collator = new Intl.Collator(undefined, { numeric: true, sensitivity: 'base' });

/** Compares two values in ascending order, numbers inside text included, case ignored. */
export function compareValues(a: SortValue, b: SortValue): number {
	const x = comparable(a);
	const y = comparable(b);
	if (typeof x === 'number' && typeof y === 'number') return x - y;
	return collator.compare(String(x), String(y));
}

/**
 * Searches, filters and sorts `rows` without changing them.
 *
 * Every word of the query must appear somewhere in the row's search text, so "osu academia"
 * finds Ohio State in a table that lists both its name and its type. Kept apart from the
 * reactive class so it can be tested without a component.
 */
export function applyTable<T>(
	rows: readonly T[],
	options: TableOptions<T>,
	state: TableState
): T[] {
	const words = state.query.toLowerCase().split(/\s+/).filter(Boolean);
	const active = (options.filters ?? []).filter((f) => state.filters[f.key]);
	const shown = rows.filter((row) => {
		if (active.some((f) => (f.value(row) ?? '') !== state.filters[f.key])) return false;
		if (!words.length) return true;
		const text = options.search(row).toLowerCase();
		return words.every((word) => text.includes(word));
	});

	const sort = state.sort ?? options.defaultSort;
	const column = sort && options.columns[sort.key];
	if (!sort || !column) return shown;
	const sign = sort.direction === 'asc' ? 1 : -1;
	// Decorated with the original index so equal values keep their order.
	return shown
		.map((row, index) => ({ row, index, value: column.value(row) }))
		.sort((a, b) => {
			const missingA = comparable(a.value) === null;
			const missingB = comparable(b.value) === null;
			if (missingA !== missingB) return missingA ? 1 : -1;
			return sign * compareValues(a.value, b.value) || a.index - b.index;
		})
		.map((entry) => entry.row);
}

/**
 * Search, sort and filter state for one admin table.
 *
 * Every admin list is small enough to hold in the browser, so this works on rows already
 * loaded and never costs a request.
 */
export class TableControls<T> {
	query = $state('');
	sort = $state<{ key: string; direction: SortDirection } | null>(null);
	filters = $state<Record<string, string>>({});

	constructor(readonly options: TableOptions<T>) {}

	/** True while a search or filter hides rows, so an empty table can say why. */
	get narrowed(): boolean {
		return !!this.query.trim() || Object.values(this.filters).some(Boolean);
	}

	apply(rows: readonly T[]): T[] {
		return applyTable(rows, this.options, {
			query: this.query,
			sort: this.sort,
			filters: this.filters
		});
	}

	/** The direction a column is sorted in, or null when another column leads. */
	directionOf(key: string): SortDirection | null {
		const sort = this.sort ?? this.options.defaultSort;
		return sort?.key === key ? sort.direction : null;
	}

	/** Sorts by `key`, flipping the direction when it already leads. */
	toggle(key: string): void {
		const current = this.directionOf(key);
		const first = this.options.columns[key]?.firstDirection ?? 'asc';
		this.sort = {
			key,
			direction: current ? (current === 'asc' ? 'desc' : 'asc') : first
		};
	}

	setFilter(key: string, value: string): void {
		this.filters = { ...this.filters, [key]: value };
	}

	clear(): void {
		this.query = '';
		this.filters = {};
	}
}
