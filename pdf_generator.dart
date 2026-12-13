import 'dart:typed_data';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import '../models/vocab_item.dart';

enum SheetMode { bilingual, cnOnly, enOnly }

class ThreeInOnePdfGenerator {
  static Future<Uint8List> buildPdf(List<VocabItem> drawnWords) async {
    final pdf = pw.Document();
    final fontRegular = await PdfGoogleFonts.notoSansSCRegular();
    final fontBold = await PdfGoogleFonts.notoSansSCBold();

    final baseStyle = pw.TextStyle(font: fontRegular, fontSize: 6.4, lineSpacing: 1.15);
    final boldStyle = pw.TextStyle(font: fontBold, fontSize: 6.6, lineSpacing: 1.15);
    final headerStyle = pw.TextStyle(font: fontBold, fontSize: 8.5);
    final cellMetaStyle = pw.TextStyle(font: fontRegular, fontSize: 5.5, color: PdfColors.grey700);

    final List<List<({int no, VocabItem item})>> buckets = List.generate(16, (_) => []);
    int cursor = 0;
    for (int cellIdx = 0; cellIdx < 16; cellIdx++) {
      final remainCells = 16 - cellIdx;
      final remainWords = drawnWords.length - cursor;
      final take = remainWords > 0 ? (remainWords / remainCells).ceil() : 0;
      for (int k = 0; k < take && cursor < drawnWords.length; k++) {
        buckets[cellIdx].add((no: cursor + 1, item: drawnWords[cursor]));
        cursor++;
      }
    }

    final pagesConfig = [
      (mode: SheetMode.bilingual, title: '表① 中英对照页（背诵 / 核对答案）'),
      (mode: SheetMode.cnOnly, title: '表② 仅中文默写页（看英填中 · 熟词生义）'),
      (mode: SheetMode.enOnly, title: '表③ 仅英文默写页（看中填英 · 拼写派生）'),
    ];

    for (final cfg in pagesConfig) {
      pdf.addPage(
        pw.Page(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.symmetric(horizontal: 8 * PdfPageFormat.mm, vertical: 7 * PdfPageFormat.mm),
          build: (context) {
            const double cellWidth = 97.0 * PdfPageFormat.mm;
            const double cellHeight = 34.5 * PdfPageFormat.mm;
            return pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.stretch,
              children: [
                pw.Container(
                  height: 7 * PdfPageFormat.mm,
                  padding: const pw.EdgeInsets.only(bottom: 2),
                  decoration: const pw.BoxDecoration(
                    border: pw.Border(bottom: pw.BorderSide(width: 1.0, color: PdfColors.black)),
                  ),
                  child: pw.Row(
                    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                    children: [
                      pw.Text('${cfg.title} · 共 ${drawnWords.length} 词', style: headerStyle),
                      pw.Text('日期：____月____日   错题数：____', style: cellMetaStyle),
                    ],
                  ),
                ),
                ...List.generate(8, (rowIdx) {
                  final leftIdx = rowIdx * 2;
                  final rightIdx = rowIdx * 2 + 1;
                  return pw.Row(
                    children: [
                      _buildFixedCell(leftIdx + 1, buckets[leftIdx], cfg.mode, cellWidth, cellHeight, baseStyle, boldStyle, cellMetaStyle),
                      _buildFixedCell(rightIdx + 1, buckets[rightIdx], cfg.mode, cellWidth, cellHeight, baseStyle, boldStyle, cellMetaStyle),
                    ],
                  );
                }),
              ],
            );
          },
        ),
      );
    }
    return pdf.save();
  }

  static pw.Widget _buildFixedCell(
    int cellIndex,
    List<({int no, VocabItem item})> entries,
    SheetMode mode,
    double width,
    double height,
    pw.TextStyle baseStyle,
    pw.TextStyle boldStyle,
    pw.TextStyle metaStyle,
  ) {
    final rangeLabel = entries.isEmpty ? '-' : '${entries.first.no}~${entries.last.no}';
    return pw.Container(
      width: width,
      height: height,
      padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 2.5),
      decoration: pw.BoxDecoration(border: pw.Border.all(width: 0.6, color: PdfColors.black)),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text('格$cellIndex ($rangeLabel)', style: metaStyle),
              pw.Text('${entries.length}词', style: metaStyle),
            ],
          ),
          pw.SizedBox(height: 1.5),
          pw.Expanded(
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              mainAxisAlignment: pw.MainAxisAlignment.spaceEvenly,
              children: entries.map((e) => _buildEntryWidget(e.no, e.item, mode, baseStyle, boldStyle)).toList(),
            ),
          ),
        ],
      ),
    );
  }

  static pw.Widget _buildEntryWidget(
    int no,
    VocabItem item,
    SheetMode mode,
    pw.TextStyle baseStyle,
    pw.TextStyle boldStyle,
  ) {
    String compactExt(String raw) {
      if (raw.isEmpty) return '';
      return raw.split('；').take(2).join('；');
    }
    final derShort = compactExt(item.derivations);
    final colShort = compactExt(item.collocations);

    if (mode == SheetMode.bilingual) {
      final line1 = '$no. ${item.word} ${item.posMeaning}';
      final sub = [
        if (item.irregular.isNotEmpty) '不规则:${item.irregular.split('（').first}',
        if (derShort.isNotEmpty) '派:$derShort',
        if (colShort.isNotEmpty) '搭:$colShort',
      ].join(' | ');
      return pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(line1, style: boldStyle, maxLines: 1, overflow: pw.TextOverflow.clip),
          if (sub.isNotEmpty) pw.Text('  $sub', style: baseStyle, maxLines: 1, overflow: pw.TextOverflow.clip),
        ],
      );
    }

    if (mode == SheetMode.cnOnly) {
      final posOnly = item.posMeaning.replaceAll(RegExp(r'[\u4e00-\u9fa5；，、。！？（）]+'), '_____');
      final colCnBlank = colShort.replaceAll(RegExp(r'（[^）]*）'), '（______）');
      final derCnBlank = derShort.replaceAll(RegExp(r'[\u4e00-\u9fa5；，、。！？]+'), '____');
      final sub = [
        if (derCnBlank.isNotEmpty) '派:$derCnBlank',
        if (colCnBlank.isNotEmpty) '搭:$colCnBlank',
      ].join(' | ');
      return pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text('$no. ${item.word} $posOnly', style: boldStyle, maxLines: 1, overflow: pw.TextOverflow.clip),
          if (sub.isNotEmpty) pw.Text('  $sub', style: baseStyle, maxLines: 1, overflow: pw.TextOverflow.clip),
        ],
      );
    }

    final cnOnly = item.posMeaning.replaceAll(RegExp(r'[A-Za-z&/]+'), '').trim();
    final derEnBlank = derShort.replaceAll(RegExp(r"[A-Za-z\-']+"), '______');
    final colEnBlank = colShort.isEmpty
        ? ''
        : colShort.split('；').map((seg) {
            final m = RegExp(r'（([^）]+)）').firstMatch(seg);
            return m != null ? '________（${m.group(1)}）' : '________';
          }).join('；');
    final sub = [
      if (item.irregular.isNotEmpty) '不规则:____________',
      if (derEnBlank.isNotEmpty) '派:$derEnBlank',
      if (colEnBlank.isNotEmpty) '搭:$colEnBlank',
    ].join(' | ');

    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Text('$no. __________  $cnOnly', style: boldStyle, maxLines: 1, overflow: pw.TextOverflow.clip),
        if (sub.isNotEmpty) pw.Text('  $sub', style: baseStyle, maxLines: 1, overflow: pw.TextOverflow.clip),
      ],
    );
  }
}
