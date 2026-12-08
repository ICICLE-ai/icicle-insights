/**
 * Builds and downloads CSV files from the tables readers already see, for reports such as NSF's
 * that need figures in a spreadsheet rather than read off a chart.
 */

type Cell = string | number | null | undefined;

/**
 * Quotes one cell per RFC 4180, and defuses spreadsheet formulas.
 *
 * Resource and organization names come from other people. A cell starting with `=`, `+`, `-` or
 * `@` would run as a formula when the file is opened, so it gets a leading apostrophe. Numbers
 * are written as they are: a negative count is still a number, not a formula.
 */
function cell(value: Cell): string {
	if (value === null || value === undefined) return '';
	if (typeof value === 'number') return String(value);
	const safe = /^[=+\-@\t\r]/.test(value) ? `'${value}` : value;
	return /[",\r\n]/.test(safe) ? `"${safe.replaceAll('"', '""')}"` : safe;
}

/** A header row and data rows as CSV text, with CRLF line ends as spreadsheets expect. */
export function toCsv(header: string[], rows: Cell[][]): string {
	return [header, ...rows].map((row) => row.map(cell).join(',')).join('\r\n') + '\r\n';
}

/** Saves CSV text as a file through a temporary link. Browser only. */
export function downloadCsv(filename: string, header: string[], rows: Cell[][]): void {
	const url = URL.createObjectURL(new Blob([toCsv(header, rows)], { type: 'text/csv' }));
	const link = document.createElement('a');
	link.href = url;
	link.download = filename;
	link.click();
	URL.revokeObjectURL(url);
}
