import 'dart:typed_data';

import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../data/acao/acao_api.dart';

String _xaf(num v) =>
    '${NumberFormat('#,##0', 'en').format(v.round()).replaceAll(',', ' ')} XAF';

String _safe(String s) => s
    .replaceAll('·', '-')
    .replaceAll(RegExp('[‘’]'), "'")
    .replaceAll(RegExp('[–—]'), '-')
    .replaceAll(RegExp(r'[^\x00-\xFF]'), '?');

final _df = DateFormat('d MMM y');

String _statusLabel(String s) => switch (s) {
      'active' => 'Active',
      'matured' => 'Matured',
      'closed' => 'Closed (withdrawn early)',
      _ => s.isEmpty ? '' : '${s[0].toUpperCase()}${s.substring(1)}',
    };

/// A4 statement of ONE savings account, built in the app from the figures
/// Nchemty's platform holds for it. It is a summary statement (balances,
/// interest, dates), not a day-by-day contribution ledger — the server has no
/// member endpoint for the ledger yet.
Future<Uint8List> buildSavingsStatementPdf({
  required String memberName,
  required AcaoSavingsAccount account,
}) async {
  const green = PdfColor.fromInt(0xFF0F4C3A);
  const gold = PdfColor.fromInt(0xFFC8962E);
  const muted = PdfColor.fromInt(0xFF5B6660);
  const line = PdfColor.fromInt(0xFFE3E0D8);

  final a = account;
  final rows = <List<String>>[
    ['Product', _safe(a.productName)],
    ['Term', _safe(a.termCode)],
    ['Status', _statusLabel(a.status)],
    ['Contributed (principal)', _xaf(a.principal)],
    [
      'Interest accrued',
      a.accruedThrough == null
          ? '${_xaf(a.accruedInterest)} (starts after day 1)'
          : '${_xaf(a.accruedInterest)} (to ${a.accruedThrough})'
    ],
    ['Rate this year', a.currentRatePa == null ? 'Not yet published' : '${a.currentRatePa}% p.a.'],
    if (a.termStart != null) ['Started', _df.format(a.termStart!)],
    if (a.maturity != null) ['Matures', _df.format(a.maturity!)],
    if (a.status == 'matured' && a.payoutPrincipal != null)
      ['Paid out', '${_xaf(a.payoutPrincipal!)} + ${_xaf(a.payoutInterest ?? 0)} interest'],
    if (a.status == 'closed' && a.payoutPrincipal != null) ...[
      ['Withdrawn early', _xaf((a.payoutPrincipal ?? 0) + (a.payoutInterest ?? 0))],
      ['Penalty forfeited', _xaf(a.penaltyForfeited ?? 0)],
    ],
  ];

  final doc = pw.Document(title: 'Nchemty savings statement');
  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4,
    margin: const pw.EdgeInsets.fromLTRB(32, 32, 32, 40),
    footer: (ctx) => pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
      pw.Text(
          'Generated ${DateFormat('d MMM y, HH:mm').format(DateTime.now())} from the Nchemty app. Amounts in XAF.',
          style: const pw.TextStyle(color: muted, fontSize: 7)),
      pw.Text('Page ${ctx.pageNumber} of ${ctx.pagesCount}', style: const pw.TextStyle(color: muted, fontSize: 7)),
    ]),
    build: (ctx) => [
      pw.Container(
        padding: const pw.EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: const pw.BoxDecoration(color: green, borderRadius: pw.BorderRadius.all(pw.Radius.circular(8))),
        child: pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
          pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            pw.Text('Nchemty Credit Union',
                style: const pw.TextStyle(color: PdfColors.white, fontSize: 14, fontWeight: pw.FontWeight.bold)),
            pw.Text('Savings account statement', style: const pw.TextStyle(color: gold, fontSize: 10)),
          ]),
          pw.Text(_safe(memberName),
              style: const pw.TextStyle(color: PdfColors.white, fontSize: 11, fontWeight: pw.FontWeight.bold)),
        ]),
      ),
      pw.SizedBox(height: 16),
      pw.Table(
        border: const pw.TableBorder(
            horizontalInside: pw.BorderSide(color: line, width: 0.5),
            bottom: pw.BorderSide(color: line, width: 0.5),
            top: pw.BorderSide(color: line, width: 0.5)),
        columnWidths: const {0: pw.FlexColumnWidth(2), 1: pw.FlexColumnWidth(3)},
        children: [
          for (final r in rows)
            pw.TableRow(children: [
              pw.Padding(
                padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 7),
                child: pw.Text(r[0], style: const pw.TextStyle(fontSize: 9, color: muted)),
              ),
              pw.Padding(
                padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 7),
                child: pw.Text(r[1], style: const pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold)),
              ),
            ]),
        ],
      ),
      pw.SizedBox(height: 14),
      pw.Text(
          'This statement summarises your savings account as held by Nchemty. '
          'Interest is accrued daily and confirmed by the credit union. For a full '
          'transaction history, contact your branch.',
          style: const pw.TextStyle(color: muted, fontSize: 8)),
    ],
  ));
  return doc.save();
}
