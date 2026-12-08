/// The code strip printed between the bottom corner squares of a question
/// paper. Mirrors `stripBits` / `decodeStrip` in the website's
/// `features/question-sets/lib/scan.ts`:
///
/// cells 0-1 = 1 0 (start guard) · 2-21 exam code (20 bits, most significant
/// first) · 22-23 set index · 24-29 CRC-6 of cells 2-23 (x^6 + x + 1, start 0)
/// · 30-31 = 0 1 (end guard).
library;

class StripCode {
  final int examCode;
  final int setIndex;
  const StripCode(this.examCode, this.setIndex);

  @override
  bool operator ==(Object other) => other is StripCode && other.examCode == examCode && other.setIndex == setIndex;
  @override
  int get hashCode => Object.hash(examCode, setIndex);
  @override
  String toString() => 'StripCode($examCode, set $setIndex)';
}

int crc6(List<int> bits) {
  var crc = 0;
  for (final b in bits) {
    final top = (crc >> 5) & 1;
    crc = (crc << 1) & 0x3f;
    if (top ^ b != 0) crc ^= 0x03;
  }
  return crc;
}

List<int> stripBits(int examCode, int setIndex) {
  if (examCode < 1 || examCode > 0xfffff) throw ArgumentError.value(examCode, 'examCode');
  if (setIndex < 0 || setIndex > 3) throw ArgumentError.value(setIndex, 'setIndex');
  final data = [for (var i = 19; i >= 0; i--) (examCode >> i) & 1, (setIndex >> 1) & 1, setIndex & 1];
  final c = crc6(data);
  return [1, 0, ...data, for (var i = 5; i >= 0; i--) (c >> i) & 1, 0, 1];
}

StripCode? decodeStrip(List<int> bits) {
  if (bits.length != 32 || bits[0] != 1 || bits[1] != 0 || bits[30] != 0 || bits[31] != 1) return null;
  final data = bits.sublist(2, 24);
  final check = bits.sublist(24, 30).fold(0, (v, b) => (v << 1) | b);
  if (crc6(data) != check) return null;
  final code = data.sublist(0, 20).fold(0, (v, b) => (v << 1) | b);
  if (code == 0) return null;
  return StripCode(code, (data[20] << 1) | data[21]);
}
