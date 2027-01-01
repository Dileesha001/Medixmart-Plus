import 'dart:io';
import 'dart:typed_data';
import 'package:path_provider/path_provider.dart';

Future<String> saveReport(Uint8List bytes, String filename, String mime) async {
  final root = Platform.isAndroid || Platform.isIOS
      ? await getApplicationDocumentsDirectory()
      : await getDownloadsDirectory() ?? await getApplicationDocumentsDirectory();
  final directory = Directory('${root.path}${Platform.pathSeparator}Medixmart Reports');
  await directory.create(recursive: true);
  final file = File('${directory.path}${Platform.pathSeparator}$filename');
  await file.writeAsBytes(bytes, flush: true);
  return file.path;
}
