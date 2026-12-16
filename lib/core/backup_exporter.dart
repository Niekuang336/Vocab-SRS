import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

Future<void> shareBackupJsonFile({
  required String jsonContent,
  required String fileName,
  required String subject,
}) async {
  final tempDir = await getTemporaryDirectory();
  final backupPath = p.join(tempDir.path, fileName);
  final file = File(backupPath);
  await file.writeAsString(jsonContent, flush: true);

  await SharePlus.instance.share(
    ShareParams(
      files: [XFile(file.path, mimeType: 'application/json')],
      subject: subject,
    ),
  );
}
