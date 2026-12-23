import 'dart:typed_data';

enum ParseMode {
  off('Off (only log raw packets)'),
  ascii('ASCII text, e.g. "923.4"'),
  i16LeX10('int16 little-endian, divide by 10'),
  u16LeX10('uint16 little-endian, divide by 10'),
  i16BeX10('int16 big-endian, divide by 10'),
  f32Le('float32 little-endian');

  final String label;
  const ParseMode(this.label);
}

/// Decodes BLE notification payloads into a temperature in °C.
///
/// The real Cyclops evo format is not public. Until it is known, pick a
/// mode / byte offset / characteristic filter in the Debug tab while pressing
/// the trigger on known targets, and see which decoding gives plausible values.
/// Once confirmed, hard-code the winning settings here.
class CyclopsParser {
  static ParseMode mode = ParseMode.off;
  static int offset = 0;
  static String charFilter = '';

  static double? parse(String charUuid, List<int> bytes) {
    final f = charFilter.trim().toLowerCase();
    if (f.isNotEmpty && !charUuid.toLowerCase().contains(f)) return null;

    final data = ByteData.sublistView(Uint8List.fromList(bytes));
    double? v;
    try {
      switch (mode) {
        case ParseMode.off:
          v = null;
        case ParseMode.ascii:
          final text = String.fromCharCodes(bytes.where((b) => b >= 32 && b < 127));
          final m = RegExp(r'-?\d+(\.\d+)?').firstMatch(text);
          v = m == null ? null : double.tryParse(m.group(0)!);
        case ParseMode.i16LeX10:
          v = data.getInt16(offset, Endian.little) / 10.0;
        case ParseMode.u16LeX10:
          v = data.getUint16(offset, Endian.little) / 10.0;
        case ParseMode.i16BeX10:
          v = data.getInt16(offset, Endian.big) / 10.0;
        case ParseMode.f32Le:
          v = data.getFloat32(offset, Endian.little);
      }
    } on RangeError {
      v = null;
    }
    if (v == null || v.isNaN || v < -50 || v > 3500) return null;
    return v;
  }

  static String hex(List<int> b) =>
      b.map((x) => x.toRadixString(16).padLeft(2, '0').toUpperCase()).join(' ');

  /// Human-readable guesses shown in the Debug tab next to each raw packet.
  static List<String> candidates(List<int> bytes) {
    final d = ByteData.sublistView(Uint8List.fromList(bytes));
    final out = <String>[];
    if (bytes.length >= 2) {
      out.add('i16LE÷10=${(d.getInt16(0, Endian.little) / 10).toStringAsFixed(1)}');
      out.add('u16LE÷10=${(d.getUint16(0, Endian.little) / 10).toStringAsFixed(1)}');
      out.add('i16BE÷10=${(d.getInt16(0, Endian.big) / 10).toStringAsFixed(1)}');
    }
    if (bytes.length >= 4) {
      out.add('f32LE=${d.getFloat32(0, Endian.little).toStringAsFixed(2)}');
    }
    final text = String.fromCharCodes(bytes.where((b) => b >= 32 && b < 127));
    if (text.isNotEmpty) out.add('ascii="$text"');
    return out;
  }
  /// خط ASCII دستگاه Cyclops L، مثل  "BCCI+1972.3"
  /// [0]=مدل  [1]=نوع بسته  [2]=واحد  [3]=حالت  [4..]=عدد
  /// خروجی بر حسب °C
  static double? parseCyclopsLine(String line) {
    if (line.length < 6) return null;
    final unit = line[2];
    final m = RegExp(r'([+-])\s*(\d+(?:\.\d+)?)').firstMatch(line.substring(4));
    if (m == null) return null; // over/under-range یا "OFF"
    var v = double.parse(m.group(2)!);
    if (m.group(1) == '-') v = -v;

    switch (unit) {
      case 'C':
        break;
      case 'F':
        v = (v - 32) * 5 / 9;
      case 'K':
        v = v - 273.15;
      case 'R':
        v = (v - 491.67) * 5 / 9;
      default:
        return null;
    }
    if (v < -50 || v > 3500) return null;
    return double.parse(v.toStringAsFixed(1));
  }
}
