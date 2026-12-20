import 'package:file_picker/file_picker.dart';

/// Windows' folder dialog; the chosen folder as a path, or null.
Future<String?> pickFolder({String? dialogTitle}) async {
  final uri = await FilePicker.pickDirectory(dialogTitle: dialogTitle);
  if (uri == null) return null;
  return uri.isScheme('file') ? uri.toFilePath(windows: true) : uri.toString();
}
