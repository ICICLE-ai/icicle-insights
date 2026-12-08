/**
 * Builds and downloads CSV files from the tables readers already see, for reports such as NSF's
 * that need figures in a spreadsheet rather than read off a chart.
 */

type Cell = string | number | null | undefined;

/**
 * Quotes one cell per RFC 4180, and defuses spreadsheet formulas.
 *
 * Resource and organization names come from other people. A cell starting with `=`, `+`, `-` or
 * `@`, or their full-width forms, would run as a formula when the file is opened, so it gets a
 * leading apostrophe. Numbers are written as they are: a negative count is still a number.
 *
 * Every text cell is quoted, not only those holding a comma. Excel in many European locales
 * splits CSV on `;`, so an unquoted `Jupyter;=1+1` became two cells there and the second ran.
 */
function cell(value: Cell): string {
	if (value === null || value === undefined) return '';
	if (typeof value === 'number') return String(value);
	const safe = /^[=+\-@\t\r＝＋－＠]/.test(value) ? `'${value}` : value;
	return `"${safe.replaceAll('"', '""')}"`;
}

/** A header row and data rows as CSV text, with CRLF line ends as spreadsheets expect. */
export function toCsv(header: string[], rows: Cell[][]): string {
	return [header, ...rows].map((row) => row.map(cell).join(',')).join('\r\n') + '\r\n';
}

/**
 * Saves CSV text as a file through a temporary link. Browser only.
 *
 * The byte-order mark makes Excel on Windows read the file as UTF-8; without it accented names
 * arrive garbled. The URL is released on a later tick, because Safari can lose a download whose
 * URL is revoked in the same task as the click.
 */
export function downloadCsv(filename: string, header: string[], rows: Cell[][]): void {
	const url = URL.createObjectURL(
		new Blob(['﻿', toCsv(header, rows)], { type: 'text/csv;charset=utf-8' })
	);
	const link = document.createElement('a');
	link.href = url;
	link.download = filename;
	link.click();
	setTimeout(() => URL.revokeObjectURL(url), 0);
}
