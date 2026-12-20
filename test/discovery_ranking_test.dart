import 'package:dge_app/features/ecosystem/domain/discovery_ranking.dart';
import 'package:dge_app/features/ecosystem/domain/ecosystem_repository.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'weights review evidence, deduplicates providers and stabilizes vote ties',
    () {
      CatalogService listing(
        String id,
        String provider,
        int count,
        int stars,
        int votes,
      ) => CatalogService(
        id: id,
        providerId: provider,
        provider: provider,
        name: id,
        description: '',
        price: votes,
        upvotes: votes,
        categoryIds: const ['food'],
        reviews: List.filled(count, ServiceReview(stars, '')),
      );

      final ranking = DiscoveryRanking(
        [
          listing('c', 'one', 1, 5, 10),
          listing('b', 'two', 20, 5, 10),
          listing('a', 'two', 10, 5, 10),
          for (var i = 0; i < 100; i++) listing('x$i', 'other', 0, 0, 2),
        ],
        const [ServiceCategory(id: 'food', name: 'Food')],
      );
      expect(ranking.highlights.length, 8);
      expect(ranking.highlights.take(3).map((s) => s.id), ['a', 'b', 'c']);
      expect(ranking.reviewed.map((s) => s.id), ['b', 'c']);
      expect(ranking.prices['food'], 2);
      expect(ranking.spotlights.single.id, 'food');
    },
  );
}
