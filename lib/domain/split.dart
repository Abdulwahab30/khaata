enum SplitMethod { equal, exact, percent, shares }

/// Splits [total] minor units in proportion to [weights] (largest remainder,
/// ties go to the earlier entry). The result always sums to [total].
/// A zero weight means "not sharing", e.g. a payer excluded from the split.
List<int> allocate(int total, List<int> weights) {
  if (total < 0 || weights.any((w) => w < 0)) {
    throw ArgumentError('negative value');
  }
  final sum = weights.fold<int>(0, (a, b) => a + b);
  if (sum == 0) throw ArgumentError('nobody to split between');
  // BigInt: total * weight can pass 2^53, which web ints cannot hold exactly.
  final t = BigInt.from(total), s = BigInt.from(sum);
  final out = <int>[], rest = <BigInt>[];
  for (final w in weights) {
    final p = t * BigInt.from(w);
    out.add((p ~/ s).toInt());
    rest.add(p % s);
  }
  var left = total - out.fold<int>(0, (a, b) => a + b);
  final order = [for (var i = 0; i < weights.length; i++) i]
    ..sort((a, b) {
      final c = rest[b].compareTo(rest[a]);
      return c != 0 ? c : a.compareTo(b);
    });
  for (var i = 0; left > 0; i++, left--) {
    out[order[i]]++;
  }
  return out;
}

class SplitException implements Exception {
  SplitException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// [values] per participant: equal -> 1 (in) or 0 (out); exact -> minor units;
/// percent -> basis points (50% = 5000); shares -> share count.
List<int> computeShares(int total, SplitMethod method, List<int> values) {
  if (total <= 0) throw SplitException('Enter an amount first');
  if (values.isEmpty || values.every((v) => v == 0)) {
    throw SplitException('Choose who is sharing this');
  }
  if (values.any((v) => v < 0)) throw SplitException('Values cannot be negative');
  final sum = values.fold<int>(0, (a, b) => a + b);
  switch (method) {
    case SplitMethod.equal:
      return allocate(total, [for (final v in values) v > 0 ? 1 : 0]);
    case SplitMethod.shares:
      return allocate(total, values);
    case SplitMethod.percent:
      if (sum != 10000) throw SplitException('Percentages must add up to 100%');
      return allocate(total, values);
    case SplitMethod.exact:
      if (sum != total) {
        throw SplitException('Amounts must add up to the total');
      }
      return List.of(values);
  }
}
