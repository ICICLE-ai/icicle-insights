import { describe, expect, it } from 'vitest';
import { toCsv } from './csv.ts';

describe('toCsv', () => {
	it('quotes every text cell, escapes quotes, and leaves numbers bare', () => {
		expect(
			toCsv(
				['Name', 'Opened'],
				[
					['Smart Labeling, Object "Detection"', 12],
					['FEAST', null]
				]
			)
		).toBe('"Name","Opened"\r\n"Smart Labeling, Object ""Detection""",12\r\n"FEAST",\r\n');
	});

	it('keeps a name from running as a spreadsheet formula', () => {
		expect(toCsv(['Name'], [['=HYPERLINK("x")'], ['@sum'], ['＝1+1'], [-3]])).toBe(
			`"Name"\r\n"'=HYPERLINK(""x"")"\r\n"'@sum"\r\n"'＝1+1"\r\n-3\r\n`
		);
	});

	it('keeps a semicolon from splitting a cell into a formula', () => {
		// Excel splits on ";" in many European locales. A quoted cell stays whole there.
		expect(toCsv(['Name'], [['Jupyter;=1+1']])).toBe(`"Name"\r\n"Jupyter;=1+1"\r\n`);
	});
});
