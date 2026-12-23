import 'dart:math';

/// فرمول دمای اصلاح‌شده (Tt) از دمای خام تیوب و دیواره، هر دو بر حسب °C.
/// اگر ورودی‌ها معتبر نباشند (مثلاً دیواره داغ‌تر از تیوب) null برمی‌گرداند.
double? correctedTemp(double rawTube, double rawWall) {
  final tubeNew = 1 / (exp(3689.23 / (rawTube + 273.15)) - 1);
  final wallNew = 0.076 / (exp(3676.41 / (rawWall + 273.15)) - 1);

  final diff = tubeNew - wallNew;
  if (!diff.isFinite || diff <= 0) return null;

  final ratio = (0.924 + diff) / diff;
  final tt = 3676.41 / log(ratio) - 273.15;
  return tt.isFinite ? tt : null;
}

/// Tt برای یک در: بزرگ‌ترین دمای تیوب‌های آن در + دمای دیواره.
/// [values] کلیدش (door, tube) است و tube=0 یعنی دیواره.
double? doorTt(Map<(int, int), double> values, int door, int maxTube) {
  double? tubeMax;
  for (var t = 1; t <= maxTube; t++) {
    final v = values[(door, t)];
    if (v != null && (tubeMax == null || v > tubeMax)) tubeMax = v;
  }
  final wall = values[(door, 0)];
  if (tubeMax == null || wall == null) return null;
  return correctedTemp(tubeMax, wall);
}