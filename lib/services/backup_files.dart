import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';

import 'backup_service.dart';

/// Platform document picker/saver; no SQLite or backup-format logic lives here.
class BackupFiles {
  Future<bool> save(Uint8List bytes, String fileName) async {
    final location = await FilePicker.saveFile(
      dialogTitle: 'Save Noti backup',
      fileName: fileName,
      bytes: bytes,
    );
    return location != null;
  }

  Future<Uint8List?> pick() async {
    final selected = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: const ['notibak'],
    );
    if (selected == null) return null;
    if (!selected.name.toLowerCase().endsWith('.notibak')) {
      throw const FormatException('Select a .notibak backup file');
    }
    final size = await selected.length();
    if (size != null && size > BackupService.maxArchiveBytes) {
      throw const FormatException('Backup exceeds 20 MB');
    }
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in selected.readAsByteStream()) {
      if (bytes.length + chunk.length > BackupService.maxArchiveBytes) {
        throw const FormatException('Backup exceeds 20 MB');
      }
      bytes.add(chunk);
    }
    return bytes.takeBytes();
  }
}
