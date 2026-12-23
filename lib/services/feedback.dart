import 'package:flutter_tts/flutter_tts.dart';
import 'package:vibration/vibration.dart';

/// Voice + vibration so the operator never has to look at the phone.
class FeedbackService {
  final FlutterTts _tts = FlutterTts();
  bool voice = true;
  bool vibrate = true;
  bool readback = false; // speak the measured temperature too

  Future<void> init() async {
    try {
      await _tts.setLanguage('en-US');
      await _tts.setSpeechRate(0.5);
      await _tts.setVolume(1.0);
    } catch (_) {}
  }

  Future<void> say(String text) async {
    if (!voice) return;
    try {
      await _tts.stop();
      await _tts.speak(text);
    } catch (_) {}
  }

  void buzzOk() {
    if (!vibrate) return;
    Vibration.vibrate(duration: 80);
  }

  void buzzError() {
    if (!vibrate) return;
    Vibration.vibrate(pattern: [0, 150, 100, 150, 100, 150]);
  }

  void buzzDone() {
    if (!vibrate) return;
    Vibration.vibrate(pattern: [0, 300, 150, 300]);
  }
}
