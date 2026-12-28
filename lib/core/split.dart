import 'models.dart';

/// How "you" appear in an outing's expenses. Everyone else is a person id.
const me = 'me';

/// Splits [amount] into [n] whole-paise shares that add up exactly.
List<int> evenShares(int amount, int n) => [for (var i = 0; i < n; i++) amount ~/ n + (i < amount % n ? 1 : 0)];

/// What each person used, whoever paid.
Map<String, int> sharesOf(List<Json> expenses) {
  final out = <String, int>{};
  for (final e in expenses) {
    final who = (e['for'] as List).cast<String>();
    for (final (i, s) in evenShares(e['amount'] as int, who.length).indexed) {
      out[who[i]] = (out[who[i]] ?? 0) + s;
    }
  }
  return out;
}

/// What each person paid minus what they used. Positive means they are owed money.
Map<String, int> netsOf(List<Json> expenses) {
  final net = {for (final e in sharesOf(expenses).entries) e.key: -e.value};
  for (final e in expenses) {
    final by = e['by'] as String;
    net[by] = (net[by] ?? 0) + (e['amount'] as int);
  }
  return net;
}

typedef Transfer = ({String from, String to, int amount});

/// A short list of payments that settles everyone: the largest debt goes to the largest credit first.
List<Transfer> settle(Map<String, int> nets) {
  final left = {...nets}..removeWhere((_, v) => v == 0);
  final out = <Transfer>[];
  while (left.length > 1) {
    final order = left.entries.toList()..sort((a, b) => a.value != b.value ? a.value.compareTo(b.value) : a.key.compareTo(b.key));
    final from = order.first, to = order.last;
    if (from.value >= 0 || to.value <= 0) break;
    final amount = -from.value < to.value ? -from.value : to.value;
    out.add((from: from.key, to: to.key, amount: amount));
    left[from.key] = from.value + amount;
    left[to.key] = to.value - amount;
    left.removeWhere((_, v) => v == 0);
  }
  return out;
}
