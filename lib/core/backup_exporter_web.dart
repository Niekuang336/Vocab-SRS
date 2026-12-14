import 'dart:convert';
import 'dart:typed_data';
import 'package:share_plus/share_plus.dart';

Future<void> shareBackupJsonFile({
  required String jsonContent,
  required String fileName,
  required String subject,
}) async {
  final bytes = Uint8List.fromList(utf8.encode(jsonContent));
  await SharePlus.instance.share(
    ShareParams(
      files: [
        XFile.fromData(
          bytes,
          mimeType: 'application/json',
          name: fileName,
        ),
      ],
      fileNameOverrides: [fileName],
      subject: subject,
    ),
  );
}
