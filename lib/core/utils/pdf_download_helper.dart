import 'package:flutter/services.dart';
import 'package:printing/printing.dart';

/// Helper terpadu untuk mengunduh/menyimpan dokumen PDF (SKL, Kartu Pelajar, SKBP, Kwitansi).
/// Selalu membuka dialog pilihan penyimpanan/berbagi sistem (`Printing.sharePdf`)
/// sehingga pengguna dapat memilih sendiri lokasi penyimpanan dokumen.
class PdfDownloadHelper {
  static Future<String> saveOrSharePdf({
    required Uint8List bytes,
    required String fileName,
    String documentLabel = 'Dokumen PDF',
  }) async {
    try {
      await Printing.sharePdf(bytes: bytes, filename: fileName);
      return '$documentLabel ($fileName) berhasil dibuat. Silakan pilih lokasi penyimpanan pada dialog sistem.';
    } on MissingPluginException {
      throw Exception(
        'Plugin dialog penyimpanan PDF belum termuat di APK. '
        'Hentikan aplikasi lalu jalankan ulang (flutter run) agar dialog pilih lokasi penyimpanan muncul.',
      );
    }
  }
}
