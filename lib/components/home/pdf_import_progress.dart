import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/pdf_import.dart';

typedef PdfImportProgressCallback = void Function(
  int done,
  int total,
  String name,
);

/// Runs [task] while showing a non-dismissible progress dialog,
/// then a snackbar with how many PDFs were imported.
Future<int?> runPdfImportWithProgress(
  BuildContext context,
  Future<int?> Function(PdfImportProgressCallback onProgress) task,
) async {
  final progress = ValueNotifier<(int, int, String)>((0, 0, ''));
  final navigator = Navigator.of(context, rootNavigator: true);
  final messenger = ScaffoldMessenger.maybeOf(context);

  var dialogOpen = false;
  void openDialog() {
    if (dialogOpen) return;
    dialogOpen = true;
    showDialog<void>(
      context: context,
      useRootNavigator: true,
      barrierDismissible: false,
      builder: (context) => PopScope(
        canPop: false,
        child: AlertDialog(
          title: const Text('Importing PDFs'),
          content: ValueListenableBuilder(
            valueListenable: progress,
            builder: (context, value, _) {
              final (done, total, name) = value;
              return Column(
                mainAxisSize: .min,
                crossAxisAlignment: .start,
                children: [
                  LinearProgressIndicator(
                    value: total == 0 ? null : done / total,
                  ),
                  const SizedBox(height: 12),
                  Text(total == 0 ? 'Getting ready…' : '$done / $total'),
                  if (name.isNotEmpty)
                    Text(
                      name,
                      maxLines: 1,
                      overflow: .ellipsis,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  int? count;
  try {
    count = await task((done, total, name) {
      progress.value = (done, total, name);
      if (total > 0) openDialog();
    });
  } finally {
    if (dialogOpen) navigator.pop();
    progress.dispose();
  }
  if (count != null) {
    messenger?.showSnackBar(
      SnackBar(content: Text('Imported $count PDF${count == 1 ? '' : 's'}')),
    );
  }
  return count;
}

/// Lets the user pick PDFs and imports them all into [parentDir]
/// (which must start and end with a slash).
Future<void> pickAndImportPdfs(BuildContext context, String parentDir) async {
  final files = await FilePicker.pickFiles(
    type: FileType.custom,
    allowedExtensions: ['pdf'],
  );
  final paths = [
    for (final file in files)
      if (file.path != null) file.path!,
  ];
  if (paths.isEmpty || !context.mounted) return;
  await runPdfImportWithProgress(context, (onProgress) async {
    var count = 0;
    for (final (i, path) in paths.indexed) {
      onProgress(i, paths.length, path.split('/').last);
      if (await PdfImport.importPdf(path, parentDir) != null) count++;
    }
    onProgress(paths.length, paths.length, '');
    return count;
  });
}
