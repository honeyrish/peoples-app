import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import 'common.dart';

/// Reads the text in a photo (business card, chat screenshot, event poster)
/// on the phone itself with ML Kit; nothing is uploaded. The text goes into
/// the note, where "Analyze with AI" can pick out names, dates and promises.
class ScanPhotoButton extends StatefulWidget {
  final ValueChanged<String> onText;
  const ScanPhotoButton({super.key, required this.onText});

  /// Joins Latin and Devanagari results, dropping lines found by both.
  static String merge(String latin, String devanagari) {
    final seen = <String>{};
    final lines = <String>[];
    for (final l in [...latin.split('\n'), ...devanagari.split('\n')]) {
      final t = l.trim();
      if (t.isNotEmpty && seen.add(t.toLowerCase())) lines.add(t);
    }
    return lines.join('\n');
  }

  @override
  State<ScanPhotoButton> createState() => _ScanPhotoButtonState();
}

class _ScanPhotoButtonState extends State<ScanPhotoButton> {
  bool _busy = false;

  Future<void> _scan(ImageSource source) async {
    final picked = await ImagePicker().pickImage(source: source, maxWidth: 2000, maxHeight: 2000);
    if (picked == null) return;
    setState(() => _busy = true);
    final latin = TextRecognizer(script: TextRecognitionScript.latin);
    final hindi = TextRecognizer(script: TextRecognitionScript.devanagiri);
    try {
      final image = InputImage.fromFilePath(picked.path);
      final a = await latin.processImage(image);
      final b = await hindi.processImage(image);
      final text = ScanPhotoButton.merge(a.text, b.text);
      if (text.isEmpty) {
        if (mounted) showSnack(context, 'No text found in that photo.');
        return;
      }
      widget.onText('From a photo:\n$text');
    } catch (e) {
      if (mounted) showSnack(context, 'Could not read the photo: $e');
    } finally {
      await latin.close();
      await hindi.close();
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _choose() async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: const Icon(Icons.photo_camera_outlined),
            title: const Text('Take a photo'),
            onTap: () => Navigator.pop(ctx, ImageSource.camera),
          ),
          ListTile(
            leading: const Icon(Icons.photo_library_outlined),
            title: const Text('Choose from gallery (e.g. a screenshot)'),
            onTap: () => Navigator.pop(ctx, ImageSource.gallery),
          ),
        ]),
      ),
    );
    if (source != null) await _scan(source);
  }

  @override
  Widget build(BuildContext context) {
    if (_busy) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 8),
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
          SizedBox(width: 12),
          Text('Reading the photo…'),
        ]),
      );
    }
    return OutlinedButton.icon(
      icon: const Icon(Icons.document_scanner_outlined),
      label: const Text('Scan a photo or screenshot'),
      onPressed: _choose,
    );
  }
}
