import { describe, expect, it } from 'vitest';
import { toCsv } from './csv.ts';

describe('toCsv', () => {
	it('quotes commas, quotes and line breaks, and leaves numbers bare', () => {
		expect(
			toCsv(
				['Name', 'Opened'],
				[
					['Smart Labeling, Object "Detection"', 12],
					['FEAST', null]
				]
			)
		).toBe('Name,Opened\r\n"Smart Labeling, Object ""Detection""",12\r\nFEAST,\r\n');
	});

	it('keeps a name from running as a spreadsheet formula', () => {
		expect(toCsv(['Name'], [['=HYPERLINK("x")'], ['@sum'], [-3]])).toBe(
			'Name\r\n"\'=HYPERLINK(""x"")"\r\n\'@sum\r\n-3\r\n'
		);
	});
});
