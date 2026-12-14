import 'workspace_api.dart';

class PointsSummary {
  const PointsSummary({
    required this.balance,
    required this.rateNaira,
    required this.walletCents,
    required this.equivalentCents,
    required this.minimum,
    required this.welcomeBonus,
    required this.history,
  });

  final int balance;
  final num rateNaira;

  int get rateCents => pointsNairaToCents(rateNaira)!;
  int totalFor(int points) => pointsNairaToCents(rateNaira * points)!;
  final int walletCents;
  final int equivalentCents;
  final int minimum;
  final int welcomeBonus;
  final List<PointsEntry> history;

  static Future<PointsSummary> load(WorkspaceApi api) async {
    final data = await api.read('points/me');
    final balance = data?['balance'];
    final rate = data?['rate_per_point'];
    final wallet = pointsNairaToCents(data?['wallet_balance_naira']);
    final equivalent = pointsNairaToCents(data?['equivalent_naira']);
    final minimum = data?['min_purchase_points'];
    final bonus = data?['signup_bonus_points'];
    final history = data?['transactions'];
    if (balance is! int ||
        rate is! num ||
        !rate.isFinite ||
        rate <= 0 ||
        wallet == null ||
        equivalent == null ||
        minimum is! int ||
        minimum < 1 ||
        bonus is! int ||
        history is! List<Object?>) {
      throw const WorkspaceFailure(
        'The server returned incomplete points details.',
      );
    }
    return PointsSummary(
      balance: balance,
      rateNaira: rate,
      walletCents: wallet,
      equivalentCents: equivalent,
      minimum: minimum,
      welcomeBonus: bonus,
      history: [
        for (final row in history.whereType<WorkspaceRow>())
          ?PointsEntry.parse(row),
      ],
    );
  }
}

enum PointsEntryKind { bonus, purchase, service, ride, adjustment }

class PointsEntry {
  const PointsEntry({
    required this.title,
    required this.delta,
    required this.kind,
    required this.status,
    this.date,
    this.payment,
  });

  final String title;
  final int delta;
  final PointsEntryKind kind;
  final String status;
  final DateTime? date;
  final PointsPayment? payment;

  static PointsEntry? parse(WorkspaceRow row) {
    final points = row['points'];
    if (points is! int) return null;
    final title = _nonEmpty(row['description']) ?? 'Points transaction';
    final type = row['type'];
    final status = _nonEmpty(row['status']) ?? '';
    final spent = type == 'spend';
    return PointsEntry(
      title: title,
      delta: spent ? -points.abs() : points,
      kind: switch (type) {
        'spend' =>
          RegExp(
                r'\b(ride|rides|trip|trips|driving)\b',
                caseSensitive: false,
              ).hasMatch(title)
              ? PointsEntryKind.ride
              : PointsEntryKind.service,
        'signup_bonus' => PointsEntryKind.bonus,
        'purchase_wallet' || 'purchase_gateway' => PointsEntryKind.purchase,
        _ => PointsEntryKind.adjustment,
      },
      status: status,
      date: DateTime.tryParse('${row['created_at'] ?? ''}'),
      payment: type == 'purchase_gateway' && status == 'pending'
          ? PointsPayment.parse(row)
          : null,
    );
  }
}

class PointsPayment {
  const PointsPayment({
    required this.reference,
    required this.points,
    required this.totalCents,
    required this.checkout,
  });

  final String reference;
  final int points;
  final int totalCents;
  final Uri checkout;

  static PointsPayment? parse(WorkspaceRow? row) {
    final reference = _nonEmpty(row?['reference']);
    final points = row?['points'];
    final total = pointsNairaToCents(
      row?['amount_naira'] ?? row?['naira_amount'],
    );
    final link = Uri.tryParse(_nonEmpty(row?['payment_link']) ?? '');
    if (reference == null ||
        points is! int ||
        points < 1 ||
        total == null ||
        total <= 0 ||
        link == null ||
        link.scheme != 'https' ||
        link.userInfo.isNotEmpty ||
        (link.host != 'monnify.com' && !link.host.endsWith('.monnify.com'))) {
      return null;
    }
    return PointsPayment(
      reference: reference,
      points: points,
      totalCents: total,
      checkout: link,
    );
  }
}

int? pointsNairaToCents(Object? value) =>
    value is num && value.isFinite ? (value * 100).round() : null;

String? _nonEmpty(Object? value) =>
    value is String && value.trim().isNotEmpty ? value.trim() : null;
