import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

// A small Excel (.xlsx) writer: text, numbers and dates, a bold header row, and
// column widths. An .xlsx file is a zip of a few XML parts; this writes the
// minimum Excel, Google Sheets and LibreOffice need.

/// One worksheet. Cells may be String, num, bool, DateTime or null (empty).
class XlsxSheet {
  XlsxSheet(this.name, this.headers, this.rows, {this.widths = const []});
  final String name;
  final List<String> headers;
  final List<List<Object?>> rows;

  /// Column widths in characters; missing ones get a default.
  final List<double> widths;
}

/// Text that a spreadsheet could run as a formula (=, +, -, @, tab, CR) gets a
/// leading apostrophe, so a customer named "=HYPERLINK(…)" stays plain text even
/// if the file is re-saved as CSV. Negative numbers are written as numbers, not text.
String formulaSafe(String s) {
  if (s.isEmpty) return s;
  const risky = {'=', '+', '-', '@', '\t', '\r'};
  return risky.contains(s[0]) ? "'$s" : s;
}

/// Characters XML 1.0 can't contain (control characters except tab, LF, CR).
final _invalidXml = RegExp('[\u0000-\u0008\u000B\u000C\u000E-\u001F￾￿]');

String _xml(String s) => s
    .replaceAll(_invalidXml, '')
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');

/// Column letters: 0 → A, 25 → Z, 26 → AA.
String columnName(int index) {
  var n = index + 1;
  final b = StringBuffer();
  while (n > 0) {
    final r = (n - 1) % 26;
    b.write(String.fromCharCode(65 + r));
    n = (n - 1) ~/ 26;
  }
  return b.toString().split('').reversed.join();
}

/// Excel stores dates as days since 30 Dec 1899 (local time, no zone).
double excelDate(DateTime d) {
  final local = DateTime.utc(d.year, d.month, d.day, d.hour, d.minute, d.second);
  return local.difference(DateTime.utc(1899, 12, 30)).inSeconds / 86400;
}

/// A sheet name Excel accepts: at most 31 characters, none of []:*?/\.
String _sheetName(String s) {
  final clean = s.replaceAll(RegExp(r'[\[\]:*?/\\]'), ' ').trim();
  return clean.isEmpty ? 'Sheet' : (clean.length > 31 ? clean.substring(0, 31) : clean);
}

// Styles (cellXfs): 0 default, 1 bold header, 2 date, 3 date and time.
const _styleHeader = 1;
const _styleDate = 2;
const _styleDateTime = 3;

String _cell(String ref, Object? v, {bool header = false}) {
  if (v == null) return '';
  if (v is num) {
    if (v.isNaN || v.isInfinite) return '';
    return '<c r="$ref"><v>$v</v></c>';
  }
  if (v is bool) return '<c r="$ref" t="b"><v>${v ? 1 : 0}</v></c>';
  if (v is DateTime) {
    final hasTime = v.hour != 0 || v.minute != 0 || v.second != 0;
    return '<c r="$ref" s="${hasTime ? _styleDateTime : _styleDate}"><v>${excelDate(v)}</v></c>';
  }
  final text = header ? v.toString() : formulaSafe(v.toString());
  final style = header ? ' s="$_styleHeader"' : '';
  return '<c r="$ref" t="inlineStr"$style><is><t xml:space="preserve">${_xml(text)}</t></is></c>';
}

String _sheetXml(XlsxSheet s) {
  final b = StringBuffer()
    ..write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
    ..write('<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">')
    // Keep the header row visible while scrolling.
    ..write('<sheetViews><sheetView workbookViewId="0"><pane ySplit="1" topLeftCell="A2" activePane="bottomLeft" state="frozen"/></sheetView></sheetViews>')
    ..write('<cols>');
  for (var i = 0; i < s.headers.length; i++) {
    final w = i < s.widths.length ? s.widths[i] : 14.0;
    b.write('<col min="${i + 1}" max="${i + 1}" width="$w" customWidth="1"/>');
  }
  b.write('</cols><sheetData>');
  void row(int r, List<Object?> cells, {bool header = false}) {
    b.write('<row r="$r">');
    for (var c = 0; c < cells.length; c++) {
      b.write(_cell('${columnName(c)}$r', cells[c], header: header));
    }
    b.write('</row>');
  }

  row(1, s.headers, header: true);
  for (var i = 0; i < s.rows.length; i++) {
    row(i + 2, s.rows[i]);
  }
  b.write('</sheetData></worksheet>');
  return b.toString();
}

const _styles = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
    '<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
    '<numFmts count="2"><numFmt numFmtId="164" formatCode="dd mmm yyyy"/>'
    '<numFmt numFmtId="165" formatCode="dd mmm yyyy hh:mm"/></numFmts>'
    '<fonts count="2"><font><sz val="11"/><name val="Calibri"/></font>'
    '<font><b/><sz val="11"/><name val="Calibri"/></font></fonts>'
    '<fills count="2"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill></fills>'
    '<borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders>'
    '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>'
    '<cellXfs count="4">'
    '<xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>'
    '<xf numFmtId="0" fontId="1" fillId="0" borderId="0" xfId="0" applyFont="1"/>'
    '<xf numFmtId="164" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/>'
    '<xf numFmtId="165" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/>'
    '</cellXfs></styleSheet>';

/// Builds the .xlsx file.
Uint8List buildXlsx(List<XlsxSheet> sheets) {
  final names = <String>[];
  for (final s in sheets) {
    var n = _sheetName(s.name);
    for (var i = 2; names.contains(n); i++) {
      n = _sheetName('${s.name} $i');
    }
    names.add(n);
  }
  final overrides = [
    for (var i = 1; i <= sheets.length; i++)
      '<Override PartName="/xl/worksheets/sheet$i.xml" '
          'ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>',
  ].join();
  final files = <String, String>{
    '[Content_Types].xml': '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
        '<Default Extension="xml" ContentType="application/xml"/>'
        '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
        '<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>'
        '$overrides</Types>',
    '_rels/.rels': '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>'
        '</Relationships>',
    'xl/workbook.xml': '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
        'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets>'
        '${[for (var i = 0; i < sheets.length; i++) '<sheet name="${_xml(names[i])}" sheetId="${i + 1}" r:id="rId${i + 1}"/>'].join()}'
        '</sheets></workbook>',
    'xl/_rels/workbook.xml.rels': '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '${[for (var i = 1; i <= sheets.length; i++) '<Relationship Id="rId$i" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet$i.xml"/>'].join()}'
        '<Relationship Id="rId${sheets.length + 1}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>'
        '</Relationships>',
    'xl/styles.xml': _styles,
    for (var i = 0; i < sheets.length; i++) 'xl/worksheets/sheet${i + 1}.xml': _sheetXml(sheets[i]),
  };
  final archive = Archive();
  for (final e in files.entries) {
    archive.addFile(ArchiveFile.bytes(e.key, utf8.encode(e.value)));
  }
  return ZipEncoder().encodeBytes(archive);
}
