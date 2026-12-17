// Money is always an int of minor units (paisa, cents). No doubles anywhere.
// ponytail: only 2-decimal currencies are offered; add a decimals table before adding JPY/KWD.
const currencyNames = {
  'PKR': 'PKR · Pakistani rupee', 'USD': 'USD · US dollar', 'EUR': 'EUR · Euro', 'GBP': 'GBP · British pound',
  'AED': 'AED · UAE dirham', 'SAR': 'SAR · Saudi riyal', 'INR': 'INR · Indian rupee',
};
const maxAmountMinor = 1000000000000;

const _symbols = {'PKR': 'Rs. ', 'USD': '\$', 'EUR': '€', 'GBP': '£', 'INR': '₹'};

String formatMoney(int minor, String currency, {bool plain = false}) {
  final abs = minor.abs();
  final whole = (abs ~/ 100).toString().replaceAllMapped(
      RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');
  final cents = abs % 100;
  final frac = cents == 0 ? '' : '.${cents.toString().padLeft(2, '0')}';
  final sign = minor < 0 ? '-' : '';
  if (plain) return '$sign${abs ~/ 100}$frac';
  return '$sign${_symbols[currency] ?? '$currency '}$whole$frac';
}

/// "1,234.5" -> 123450. Returns null for anything that is not a valid amount.
int? parseMoney(String input) {
  final m = RegExp(r'^(\d{1,11})(?:\.(\d{0,2}))?$')
      .firstMatch(input.replaceAll(',', '').trim());
  if (m == null) return null;
  final minor =
      int.parse(m[1]!) * 100 + int.parse((m[2] ?? '').padRight(2, '0'));
  return minor <= maxAmountMinor ? minor : null;
}
