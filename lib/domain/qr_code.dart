/// What a Khaata QR code says. Anything else scanned is ignored.
sealed class QrCode {}

/// A person: their name, and their account code once they have an account.
class PersonCode extends QrCode {
  PersonCode(this.name, this.code);
  final String name;
  final String? code;
}

/// An invitation into one khaata.
class JoinCode extends QrCode {
  JoinCode(this.bookId, this.token, this.name);
  final String bookId, token, name;
}

String personQr(String name, String code) => Uri(
    scheme: 'khaata', path: 'person', queryParameters: {'name': name, if (code.isNotEmpty) 'code': code}).toString();

String joinQr(String bookId, String token, String name) =>
    Uri(scheme: 'khaata', path: 'join', queryParameters: {'book': bookId, 'token': token, 'name': name}).toString();

/// Camera input is untrusted: returns null unless every field is sensible.
QrCode? parseQr(String raw) {
  if (raw.length > 600) return null;
  final uri = Uri.tryParse(raw);
  if (uri == null || uri.scheme != 'khaata') return null;
  final Map<String, String> q;
  try {
    q = uri.queryParameters;
  } on Object {
    return null; // malformed percent-encoding
  }
  final name = q['name']?.trim() ?? '';
  if (name.isEmpty || name.length > 60) return null;
  final uuid = RegExp(r'^[0-9a-fA-F-]{36}$');
  return switch (uri.path) {
    'person' => PersonCode(name, q['code']),
    'join' when uuid.hasMatch(q['book'] ?? '') && (q['token'] ?? '').isNotEmpty => JoinCode(q['book']!, q['token']!, name),
    _ => null,
  };
}
