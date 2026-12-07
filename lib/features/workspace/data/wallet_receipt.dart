import 'dart:typed_data';

import 'package:pdf/widgets.dart' as pw;

Future<Uint8List> buildWalletReceipt(
  List<(String, String)> rows,
  ByteData fontData,
) {
  final font = pw.Font.ttf(fontData);
  final doc = pw.Document(
    title: 'DGE Wallet Payment Receipt',
    author: 'DGE Space',
  );
  doc.addPage(
    pw.Page(
      theme: pw.ThemeData.withFont(base: font, bold: font),
      build: (_) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text('DGE SPACE', style: const pw.TextStyle(fontSize: 13)),
          pw.SizedBox(height: 10),
          pw.Text(
            'Wallet Payment Receipt',
            style: const pw.TextStyle(fontSize: 23),
          ),
          pw.SizedBox(height: 20),
          for (final (label, value) in rows)
            pw.Padding(
              padding: const pw.EdgeInsets.only(bottom: 10),
              child: pw.Text('$label: $value'),
            ),
        ],
      ),
    ),
  );
  return doc.save();
}
