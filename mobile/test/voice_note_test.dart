import 'package:flutter_test/flutter_test.dart';
import 'package:peoples_app/widgets/voice_note_button.dart';

void main() {
  test('quiet recordings are not treated as speech', () {
    expect(VoiceNoteButton.hasSpeechLevel([-70, -62, -58]), isFalse); // quiet room
    expect(VoiceNoteButton.hasSpeechLevel([-160, -160]), isFalse); // silent mic
  });

  test('speech levels pass', () {
    expect(VoiceNoteButton.hasSpeechLevel([-60, -28, -35]), isTrue);
    expect(VoiceNoteButton.hasSpeechLevel([-60, -45]), isTrue); // threshold
  });

  test('no level information (all 0.0, or none) is left for the backend to judge', () {
    expect(VoiceNoteButton.hasSpeechLevel([0.0, 0.0, 0.0]), isTrue);
    expect(VoiceNoteButton.hasSpeechLevel([]), isTrue);
    // A real reading among 0.0s is used.
    expect(VoiceNoteButton.hasSpeechLevel([0.0, -70, 0.0]), isFalse);
  });
}
