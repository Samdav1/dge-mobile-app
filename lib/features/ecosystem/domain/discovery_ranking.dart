import 'ecosystem_repository.dart';

/// Ranks a bounded discovery sample. Catalog-wide ranks belong on the server.
class DiscoveryRanking {
  DiscoveryRanking(
    List<CatalogService> sample,
    List<ServiceCategory> categories,
  ) {
    highlights.addAll(sample);
    highlights.sort((a, b) {
      final votes = b.upvotes.compareTo(a.upvotes);
      return votes != 0 ? votes : a.id.compareTo(b.id);
    });
    if (highlights.length > 8) highlights.removeRange(8, highlights.length);

    final scores = <String, double>{};
    for (final service in sample) {
      if (service.reviews.isNotEmpty) {
        final sum = service.reviews.fold<int>(0, (n, r) => n + r.rating);
        scores[service.id] = (sum + 20) / (service.reviews.length + 5);
        reviewed.add(service);
      }
      for (final id in service.categoryIds) {
        final previous = prices[id];
        if (previous == null || service.price < previous) {
          prices[id] = service.price;
        }
      }
    }
    reviewed.sort((a, b) {
      final score = scores[b.id]!.compareTo(scores[a.id]!);
      if (score != 0) return score;
      final count = b.reviews.length.compareTo(a.reviews.length);
      return count != 0 ? count : a.id.compareTo(b.id);
    });
    final providers = <String>{};
    reviewed.removeWhere(
      (s) => providers.length >= 3 || !providers.add(s.providerId),
    );
    spotlights.addAll(
      categories.where((c) => prices.containsKey(c.id)).take(3),
    );
  }

  final highlights = <CatalogService>[];
  final reviewed = <CatalogService>[];
  final prices = <String, num>{};
  final spotlights = <ServiceCategory>[];
}
