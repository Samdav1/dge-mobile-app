import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show FutureProviderFamily;

import '../../auth/presentation/auth_controller.dart';
import '../domain/ecosystem_repository.dart';

final ecosystemRepositoryProvider = Provider<EcosystemRepository>(
  (ref) => throw const EcosystemFailure(
    'Connect to the service catalog to continue.',
  ),
);

String _accessToken(Ref ref) {
  final session = ref.watch(
    authControllerProvider.select((state) => state.session),
  );
  if (session == null) throw const EcosystemFailure('Sign in to continue.');
  return session.accessToken;
}

final FutureProvider<List<ServiceCategory>> categoriesProvider =
    FutureProvider.autoDispose<List<ServiceCategory>>(
      (ref) =>
          ref.watch(ecosystemRepositoryProvider).categories(_accessToken(ref)),
      retry: (_, _) => null,
    );

final FutureProviderFamily<List<CatalogService>, CatalogQuery>
servicesProvider = FutureProvider.autoDispose
    .family<List<CatalogService>, CatalogQuery>(
      (ref, query) => ref
          .watch(ecosystemRepositoryProvider)
          .services(_accessToken(ref), query),
      retry: (_, _) => null,
    );

final FutureProviderFamily<List<EcosystemEntry>, EcosystemSection>
ecosystemEntriesProvider = FutureProvider.autoDispose
    .family<List<EcosystemEntry>, EcosystemSection>(
      (ref, section) => ref
          .watch(ecosystemRepositoryProvider)
          .entries(_accessToken(ref), section),
      retry: (_, _) => null,
    );

final FutureProviderFamily<List<PostedJob>, JobQuery> postedJobsProvider =
    FutureProvider.autoDispose.family<List<PostedJob>, JobQuery>((
      ref,
      query,
    ) async {
      final jobs = await ref
          .watch(ecosystemRepositoryProvider)
          .jobs(_accessToken(ref), query);
      final byId = <String, PostedJob>{};
      for (final job in jobs) {
        byId.putIfAbsent(job.id, () => job);
      }
      return byId.values.toList()..sort((a, b) {
        final date = b.createdAt.compareTo(a.createdAt);
        return date != 0 ? date : a.id.compareTo(b.id);
      });
    }, retry: (_, _) => null);

final FutureProviderFamily<List<OwnedService>, int> ownedServicesProvider =
    FutureProvider.autoDispose.family<List<OwnedService>, int>(
      (ref, offset) => ref
          .watch(ecosystemRepositoryProvider)
          .ownedServices(_accessToken(ref), offset),
      retry: (_, _) => null,
    );

final FutureProviderFamily<PostedJob, String> jobDetailsProvider =
    FutureProvider.autoDispose.family<PostedJob, String>(
      (ref, id) => ref
          .watch(ecosystemRepositoryProvider)
          .jobDetails(_accessToken(ref), id),
      retry: (_, _) => null,
    );

final FutureProvider<List<OwnedService>> bidServicesProvider =
    FutureProvider.autoDispose<List<OwnedService>>(
      (ref) =>
          ref.watch(ecosystemRepositoryProvider).bidServices(_accessToken(ref)),
      retry: (_, _) => null,
    );

final FutureProvider<List<JobContract>> jobContractsProvider =
    FutureProvider.autoDispose<List<JobContract>>(
      (ref) =>
          ref.watch(ecosystemRepositoryProvider).contracts(_accessToken(ref)),
      retry: (_, _) => null,
    );

final FutureProviderFamily<JobContract, String> jobContractProvider =
    FutureProvider.autoDispose.family<JobContract, String>(
      (ref, id) => ref
          .watch(ecosystemRepositoryProvider)
          .contract(_accessToken(ref), id),
      retry: (_, _) => null,
    );

final FutureProvider<String> currentUserIdProvider =
    FutureProvider.autoDispose<String>(
      (ref) => ref
          .watch(ecosystemRepositoryProvider)
          .currentUserId(_accessToken(ref)),
      retry: (_, _) => null,
    );
