import 'job_location.dart';

typedef CatalogQuery = ({
  String search,
  String? categoryId,
  int offset,
  String? type,
});

class ServiceCategory {
  const ServiceCategory({
    required this.id,
    required this.name,
    this.description,
    this.count,
    this.icon,
  });

  final String id;
  final String name;
  final String? description;
  final int? count;
  final String? icon;
}

class CatalogService {
  const CatalogService({
    required this.id,
    required this.providerId,
    required this.provider,
    required this.name,
    required this.description,
    required this.price,
    required this.upvotes,
    required this.categoryIds,
    required this.reviews,
    this.image,
    this.type,
    this.status,
    this.providerBio,
    this.publicLinks = const {},
  });

  final String id;
  final String providerId;
  final String provider;
  final String name;
  final String description;
  final num price;
  final int upvotes;
  final List<String> categoryIds;
  final List<ServiceReview> reviews;
  final Uri? image;
  final String? type;
  final String? status;
  final String? providerBio;
  final Map<String, Uri> publicLinks;

  double? get averageRating => reviews.isEmpty
      ? null
      : reviews.fold<int>(0, (sum, review) => sum + review.rating) /
            reviews.length;
}

class ServiceReview {
  const ServiceReview(this.rating, this.comment, {this.createdAt});

  final int rating;
  final String comment;
  final DateTime? createdAt;
}

enum EcosystemSection { escrow, wallet, notifications, requests, ongoing }

typedef EcosystemEntry = ({String title, String? subtitle});

enum EcosystemFailureKind {
  request,
  connection,
  timeout,
  unconfirmed,
  signIn,
  access,
  validation,
  conflict,
  wallet,
  rateLimit,
  unavailable,
}

class EcosystemFailure implements Exception {
  const EcosystemFailure(
    this.message, {
    this.kind = EcosystemFailureKind.request,
    this.requiresRefresh = false,
  });

  final String message;
  final EcosystemFailureKind kind;
  final bool requiresRefresh;
}

abstract interface class EcosystemRepository {
  static const pageSize = 100;
  static const catalogPageSize = 24;

  Future<List<ServiceCategory>> categories(String accessToken);

  Future<List<CatalogService>> services(String accessToken, CatalogQuery query);

  Future<List<EcosystemEntry>> entries(
    String accessToken,
    EcosystemSection section,
  );

  Future<List<PostedJob>> jobs(String accessToken, JobQuery query);

  Future<List<JobContract>> contracts(String accessToken);

  Future<JobContract> contract(String accessToken, String id);

  Future<String> currentUserId(String accessToken);

  Future<void> actOnContract(
    String accessToken,
    String id,
    EscrowAction action,
  );

  Future<PostedJob> jobDetails(String accessToken, String jobId);

  Future<List<OwnedService>> bidServices(String accessToken);

  Future<void> bidOnJob(String accessToken, String jobId, JobBid bid);

  Future<void> postJob(
    String accessToken,
    JobDraft job, {
    JobLocation? location,
    String paymentMethod = 'platform',
    String? imagePath,
  });

  Future<String> uploadJobImage(String accessToken, ServiceImage image);

  Future<List<OwnedService>> ownedServices(String accessToken, int offset);

  Future<void> saveService(
    String accessToken,
    ServiceDraft service, {
    OwnedService? original,
    String? categoryId,
    double? discountPercent,
    String? keywords,
    ServiceImage? image,
  });

  Future<void> requestService(
    String accessToken,
    CatalogService service, {
    ServiceOffer? offer,
  });
}

typedef JobQuery = ({
  String search,
  String country,
  String state,
  String city,
  String? categoryId,
  bool mine,
  bool nearMe,
});

typedef PostedJob = ({
  String id,
  DateTime createdAt,
  String? poster,
  Uri? image,
  int? bidCount,
  String paymentMethod,
  String title,
  String description,
  String status,
  String? category,
  int minCents,
  int maxCents,
});

typedef JobDraft = ({
  String title,
  String description,
  String categoryId,
  int minCents,
  int maxCents,
});

typedef OwnedService = ({
  CatalogService service,
  String status,
  String type,
  bool discount,
  num discountPercent,
});

typedef ServiceDraft = ({
  String name,
  String description,
  num price,
  String type,
});

typedef ServiceImage = ({
  String filename,
  String mimeType,
  int length,
  Stream<List<int>> Function() openRead,
});

typedef JobBid = ({String serviceId, int cents, String message});

enum EscrowAction { release, dispute, refund }

typedef JobSubmission = ({
  String id,
  String? text,
  DateTime createdAt,
  List<Uri> images,
  List<Uri> attachments,
});

typedef JobContract = ({
  String id,
  String title,
  String? description,
  String status,
  int amountCents,
  String? currency,
  String? paymentMethod,
  String? payerId,
  String? payerName,
  String? payeeId,
  String? provider,
  String? providerEmail,
  DateTime createdAt,
  List<JobSubmission> submissions,
});

typedef ServiceOffer = ({int cents, String message});
