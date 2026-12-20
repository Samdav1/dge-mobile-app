import 'dart:convert';

import 'package:dio/dio.dart';

import '../domain/ecosystem_repository.dart';
import 'ecosystem_api_failure.dart';
import '../domain/job_location.dart';

class ApiEcosystemRepository implements EcosystemRepository {
  const ApiEcosystemRepository(this._dio);

  final Dio _dio;

  @override
  Future<List<ServiceCategory>> categories(String accessToken) async {
    final rows = await _get('service_category/categories/', accessToken);
    return rows.map((row) {
      return ServiceCategory(
        id: _requiredString(row, 'id'),
        name: _requiredString(row, 'name'),
        description: _string(row['description']),
        count: _int(row['service_count']),
        icon: _string(row['icon']),
      );
    }).toList();
  }

  @override
  Future<List<CatalogService>> services(
    String accessToken,
    CatalogQuery query,
  ) async {
    final rows = await _get(
      'services/services/',
      accessToken,
      query: {
        'status': 'approved',
        'offset': query.offset,
        'limit': EcosystemRepository.catalogPageSize + 1,
        if (query.search.isEmpty &&
            query.categoryId == null &&
            query.type == null)
          'sort_by': 'trending',
        if (query.search.isNotEmpty) 'search': query.search,
        'category_id': ?query.categoryId,
        'type': ?query.type,
      },
    );
    return rows.map(_service).toList();
  }

  CatalogService _service(Map<String, Object?> row) {
    final price = row['price'];
    if (price is! num || !price.isFinite || price < 0) {
      throw const EcosystemFailure('A service returned an invalid price.');
    }
    final profile = row['profile'];
    final provider = profile is Map<String, Object?>
        ? [
            _string(profile['first_name']),
            _string(profile['last_name']),
          ].nonNulls.join(' ')
        : '';
    final reviews = <String, ServiceReview>{};
    final publicLinks = <String, Uri>{};
    for (final portfolio in _maps(row['portfolio'])) {
      if (portfolio['visibility'] == 'public') {
        for (final field in [
          'website',
          'facebook',
          'instagram',
          'twitter',
          'youtube',
        ]) {
          final link = Uri.tryParse(_string(portfolio[field]) ?? '');
          if (link != null &&
              link.scheme == 'https' &&
              link.host.isNotEmpty &&
              link.userInfo.isEmpty) {
            publicLinks.putIfAbsent(field, () => link);
          }
        }
      }
      for (final review in _maps(portfolio['reviews'])) {
        final id = _string(review['id']);
        final rating = _int(review['rating']);
        if (id != null && rating != null && rating >= 1 && rating <= 5) {
          reviews[id] = ServiceReview(
            rating,
            _string(review['comment']) ?? '',
            createdAt: DateTime.tryParse(_string(review['created_at']) ?? ''),
          );
        }
      }
    }
    final image = Uri.tryParse(_string(row['image']) ?? '');
    return CatalogService(
      id: _requiredString(row, 'id'),
      providerId: _requiredString(row, 'user_id'),
      provider: provider.isEmpty ? _requiredString(row, 'username') : provider,
      type: _string(row['type']),
      status: _string(row['status']),
      providerBio: profile is Map<String, Object?>
          ? _string(profile['bio'])
          : null,
      name: _requiredString(row, 'name'),
      description: _string(row['description']) ?? '',
      price: price,
      upvotes: _int(row['upvotes']) ?? 0,
      categoryIds: _maps(row['categories'])
          .map((category) => _string(category['id']))
          .nonNulls
          .toList(),
      reviews: reviews.values.toList(),
      publicLinks: publicLinks,
      image: image != null && image.scheme == 'https' && image.host.isNotEmpty
          ? image
          : null,
    );
  }

  @override
  Future<List<EcosystemEntry>> entries(
    String accessToken,
    EcosystemSection section,
  ) async {
    final path = switch (section) {
      EcosystemSection.escrow => 'escrow/escrows/',
      EcosystemSection.wallet => 'wallets/get_user_wallet',
      EcosystemSection.notifications => 'notifications/notifications/',
      EcosystemSection.requests ||
      EcosystemSection.ongoing => 'price_negotiation/',
    };
    final rows = await _get(path, accessToken);
    return rows
        .where(
          (row) =>
              section != EcosystemSection.ongoing ||
              row['status'] == 'accepted',
        )
        .map((row) {
          return switch (section) {
            EcosystemSection.escrow => (
              title: 'Escrow · ${_requiredString(row, 'status')}',
              subtitle: _amount(row['amount_cents']),
            ),
            EcosystemSection.wallet => (
              title: _requiredString(row, 'wallet_type'),
              subtitle: [
                _string(row['currency']),
                _amount(row['balance_cents']),
              ].nonNulls.join(' '),
            ),
            EcosystemSection.notifications => (
              title: _requiredString(row, 'message'),
              subtitle: row['is_read'] == false ? 'Unread' : null,
            ),
            EcosystemSection.requests || EcosystemSection.ongoing => (
              title: _requestTitle(row),
              subtitle: _string(row['status']),
            ),
          };
        })
        .toList();
  }

  @override
  Future<List<JobContract>> contracts(String accessToken) async {
    final rows = await _get('escrow/escrows/', accessToken);
    return rows.map(_contract).toList();
  }

  @override
  Future<JobContract> contract(String accessToken, String id) async =>
      _contract(
        await _object('escrow/escrows/${Uri.encodeComponent(id)}', accessToken),
      );

  @override
  Future<String> currentUserId(String accessToken) async =>
      _requiredString(await _object('users/me', accessToken), 'id');

  @override
  Future<void> actOnContract(
    String accessToken,
    String id,
    EscrowAction action,
  ) => _write(
    'escrow/escrows/${Uri.encodeComponent(id)}/${action.name}',
    accessToken,
    'POST',
    null,
  );

  JobContract _contract(Map<String, Object?> row) {
    final payer = _map(row['payer_wallet']);
    final payee = _map(row['payee_wallet']);
    final negotiation = _map(row['price_negotiation']);
    final service = _map(negotiation['services']);
    final payeeId = _string(payee['user_id']);
    final participants = [
      _map(negotiation['initiator']),
      _map(negotiation['receiver']),
    ];
    final payerId = _string(payer['user_id']);
    Map<String, Object?> participant(String? id) => id == null
        ? const {}
        : participants.firstWhere(
            (user) => user['id'] == id,
            orElse: () => const {},
          );
    final provider = participant(payeeId);
    final amount = _int(row['amount_cents']);
    if (amount == null || amount < 0) {
      throw const EcosystemFailure(
        'The server returned an invalid escrow amount.',
      );
    }
    return (
      id: _requiredString(row, 'id'),
      title: _string(service['name']) ?? 'Service contract',
      description: _string(service['description']),
      status: _requiredString(row, 'status'),
      amountCents: amount,
      currency: _string(payer['currency']) ?? _string(payee['currency']),
      paymentMethod: _string(row['payment_method']),
      payerId: payerId,
      payerName: _string(participant(payerId)['username']),
      payeeId: payeeId,
      provider: _string(provider['username']) ?? _string(service['username']),
      providerEmail: _string(provider['email']),
      createdAt: _date(row),
      submissions: _maps(row['submissions']).map(_submission).toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt)),
    );
  }

  JobSubmission _submission(Map<String, Object?> row) => (
    id: _requiredString(row, 'id'),
    text: _string(row['text']),
    createdAt: _date(row),
    images: _links(row['image_urls']).toList(),
    attachments: {
      ..._links(row['file_urls']),
      ..._links(row['links']),
    }.toList(),
  );

  DateTime _date(Map<String, Object?> row) =>
      DateTime.tryParse(_requiredString(row, 'created_at')) ??
      (throw const EcosystemFailure('The server returned an invalid date.'));

  Iterable<Uri> _links(Object? value) => value is List<Object?>
      ? value
            .whereType<String>()
            .map(Uri.tryParse)
            .nonNulls
            .where(
              (uri) =>
                  uri.scheme == 'https' &&
                  uri.host.isNotEmpty &&
                  uri.userInfo.isEmpty,
            )
      : const [];

  Map<String, Object?> _map(Object? value) =>
      value is Map<String, Object?> ? value : const {};

  Future<Map<String, Object?>> _object(String path, String accessToken) async {
    try {
      final result = await _dio.get<Object?>(
        path,
        options: _options(accessToken),
      );
      final body = result.data;
      if (body is Map<String, Object?>) return body;
      throw const EcosystemFailure(
        'The server returned an unexpected response.',
      );
    } on DioException catch (error) {
      throw ecosystemApiFailure(error);
    }
  }

  @override
  Future<List<PostedJob>> jobs(String accessToken, JobQuery query) async {
    final rows = await _get(
      query.mine ? 'posted_jobs/me' : 'posted_jobs/',
      accessToken,
      query: query.mine
          ? null
          : {
              if (query.search.isNotEmpty) 'search': query.search,
              if (query.country.isNotEmpty) 'country': query.country,
              if (query.state.isNotEmpty) 'state': query.state,
              if (query.city.isNotEmpty) 'city': query.city,
              'category_id': ?query.categoryId,
              if (query.nearMe) 'near_me': true,
            },
    );
    return rows.map(_postedJob).toList();
  }

  PostedJob _postedJob(Map<String, Object?> row) {
    final category = row['category'];
    final user = row['user'];
    final date = DateTime.tryParse(_requiredString(row, 'created_at'));
    final min = _int(row['min_price_cents']);
    final max = _int(row['max_price_cents']);
    if (date == null || min == null || max == null || min < 0 || max < min) {
      throw const EcosystemFailure('The server returned invalid job details.');
    }
    return (
      id: _requiredString(row, 'id'),
      title: _requiredString(row, 'title'),
      description: _requiredString(row, 'description'),
      status: _requiredString(row, 'status'),
      paymentMethod: _requiredString(row, 'payment_method'),
      createdAt: date,
      bidCount: _int(row['bid_count']),
      poster: user is Map<String, Object?> ? _string(user['username']) : null,
      image: _postedJobImage(_string(row['image'])),
      category: category is Map<String, Object?>
          ? _string(category['name'])
          : null,
      minCents: min,
      maxCents: max,
    );
  }

  @override
  Future<PostedJob> jobDetails(String accessToken, String jobId) async {
    try {
      final response = await _dio.get<Map<String, Object?>>(
        'posted_jobs/${Uri.encodeComponent(jobId)}',
        options: _options(accessToken),
      );
      final data = response.data;
      if (data == null) {
        throw const EcosystemFailure('The server returned no job details.');
      }
      return _postedJob(data);
    } on DioException catch (error) {
      throw ecosystemApiFailure(error);
    }
  }

  @override
  Future<List<OwnedService>> bidServices(String accessToken) async {
    final listings = <String, OwnedService>{};
    var offset = 0;
    while (true) {
      final page = await _ownedServices(
        accessToken,
        offset,
        status: 'approved',
      );
      final previousCount = listings.length;
      for (final listing in page) {
        if (listing.status == 'approved') {
          listings[listing.service.id] = listing;
        }
      }
      if (page.length < EcosystemRepository.pageSize ||
          listings.length == previousCount) {
        break;
      }
      offset += page.length;
    }
    return listings.values.toList();
  }

  @override
  Future<void> bidOnJob(String accessToken, String jobId, JobBid bid) => _write(
    'price_negotiation/posted_job/${Uri.encodeComponent(jobId)}/bid',
    accessToken,
    'POST',
    {
      'service_id': bid.serviceId,
      'proposed_price_cents': bid.cents,
      if (bid.message.isNotEmpty) 'message': bid.message,
    },
  );

  Uri? _postedJobImage(String? value) {
    if (value == null) return null;
    final image = Uri.tryParse(value);
    if (image == null || image.userInfo.isNotEmpty) return null;
    if (image.scheme == 'https' && image.host.isNotEmpty) return image;
    if (image.hasAuthority ||
        image.hasScheme ||
        !RegExp(r'^/static/posted_jobs/[a-zA-Z0-9_-]+\.[a-zA-Z0-9]+$')
            .hasMatch(image.path)) {
      return null;
    }
    final base = Uri.tryParse(_dio.options.baseUrl);
    if (base == null || base.host.isEmpty) return null;
    return base.resolve(image.path);
  }

  @override
  Future<void> postJob(
    String accessToken,
    JobDraft job, {
    JobLocation? location,
    String paymentMethod = 'platform',
    String? imagePath,
  }) async {
    try {
      await _dio.post<Object?>(
        'posted_jobs/',
        options: _options(accessToken),
        data: {
          'title': job.title,
          'description': location == null
              ? job.description
              : descriptionWithJobLocation(job.description, location),
          'category_id': job.categoryId,
          'min_price_cents': job.minCents,
          'max_price_cents': job.maxCents,
          'payment_method': paymentMethod,
          'image': ?imagePath,
        },
      );
    } on DioException catch (error) {
      final body = error.response?.data;
      final detail = body is Map<String, Object?> ? body['detail'] : null;
      if (detail is String &&
          (detail.startsWith('Insufficient wallet balance') ||
              detail.startsWith('No deposit wallet found'))) {
        throw const EcosystemFailure(
          'Fund your wallet to cover the maximum budget or choose cash.',
          kind: EcosystemFailureKind.validation,
        );
      }
      if (error.response?.statusCode == 403 &&
          detail is String &&
          detail.startsWith('KYC verification required')) {
        throw const EcosystemFailure(
          'Verify your identity before posting a job.',
          kind: EcosystemFailureKind.access,
        );
      }
      throw ecosystemApiFailure(
        error,
        checkBeforeRetry:
            'Your entry may have been saved. '
            'Check My Jobs → Posted before trying again.',
      );
    }
  }

  @override
  Future<String> uploadJobImage(String accessToken, ServiceImage image) async {
    try {
      final response = await _dio.post<Object?>(
        'media/upload/job-image',
        options: _options(accessToken),
        data: FormData.fromMap({
          'file': MultipartFile.fromStream(
            image.openRead,
            image.length,
            filename: image.filename,
            contentType: DioMediaType.parse(image.mimeType),
          ),
        }),
      );
      final body = response.data;
      final path = body is Map<String, Object?> ? _string(body['url']) : null;
      if (_postedJobImage(path) == null) {
        throw const EcosystemFailure('The cover image could not be saved.');
      }
      return path!;
    } on DioException catch (error) {
      final failure = ecosystemApiFailure(error);
      if (failure.kind != EcosystemFailureKind.request) throw failure;
      throw const EcosystemFailure(
        'Could not upload the cover image. Try again.',
      );
    }
  }

  @override
  Future<List<OwnedService>> ownedServices(String accessToken, int offset) =>
      _ownedServices(accessToken, offset);

  Future<List<OwnedService>> _ownedServices(
    String accessToken,
    int offset, {
    String? status,
  }) async {
    final rows = await _get(
      'services/services/',
      accessToken,
      query: {
        'only_mine': true,
        'status': ?status,
        'offset': offset,
        'limit': EcosystemRepository.pageSize,
      },
    );
    return rows
        .map(
          (row) => (
            service: _service(row),
            status: _requiredString(row, 'status'),
            type: _requiredString(row, 'type'),
            discount: row['discount'] == true,
            discountPercent: row['discount_percent'] is num
                ? row['discount_percent']! as num
                : 0,
          ),
        )
        .toList();
  }

  @override
  Future<void> saveService(
    String accessToken,
    ServiceDraft service, {
    OwnedService? original,
    String? categoryId,
    double? discountPercent,
    String? keywords,
    ServiceImage? image,
  }) async {
    final data = FormData.fromMap({
      'name': service.name,
      'description': service.description,
      'price': service.price,
      'service_type': service.type,
      if (categoryId != null) 'category_ids': jsonEncode([categoryId]),
      'discount': original?.discount ?? (discountPercent != null),
      'discount_percent': ?(discountPercent ?? original?.discountPercent),
      if (keywords != null) ...{
        // The creation endpoint currently persists keywords as metadata.
        'meta_tags': keywords,
        'keywords': keywords,
      },
      if (image != null)
        'image': MultipartFile.fromStream(
          image.openRead,
          image.length,
          filename: image.filename,
          contentType: DioMediaType.parse(image.mimeType),
        ),
    });
    try {
      await _dio.request<Object?>(
        original == null
            ? 'services/services/'
            : 'services/services/${Uri.encodeComponent(original.service.id)}',
        options: _options(accessToken)
          ..method = original == null ? 'POST' : 'PUT',
        data: data,
      );
    } on DioException catch (error) {
      final response = error.response;
      final body = response?.data;
      if (original == null && response?.statusCode == 403 && body is Map) {
        final detail = body['detail'];
        if (detail is String &&
            detail.startsWith('KYC verification required')) {
          throw const EcosystemFailure(
            'Verify your identity before listing a service.',
            kind: EcosystemFailureKind.access,
          );
        }
        if (detail is String &&
            detail.startsWith('Email verification required')) {
          throw const EcosystemFailure(
            'Verify your email before listing a service.',
            kind: EcosystemFailureKind.access,
          );
        }
      }
      throw ecosystemApiFailure(
        error,
        checkBeforeRetry: original == null
            ? 'Your entry may have been saved. '
                  'Check My Jobs → My Services before trying again.'
            : null,
      );
    }
  }

  Future<void> _write(
    String path,
    String accessToken,
    String method,
    Object? data, {
    EcosystemFailure Function(DioException)? mapFailure,
  }) async {
    try {
      await _dio.request<Object?>(
        path,
        options: _options(accessToken)..method = method,
        data: data,
      );
    } on DioException catch (error) {
      throw mapFailure?.call(error) ?? ecosystemApiFailure(error);
    }
  }

  String _requestTitle(Map<String, Object?> row) {
    final service = row['services'];
    return (service is Map<String, Object?>
            ? _string(service['name'])
            : null) ??
        'Service request';
  }

  @override
  Future<void> requestService(
    String accessToken,
    CatalogService service, {
    ServiceOffer? offer,
  }) => _write('price_negotiation/', accessToken, 'POST', {
    'service_id': service.id,
    'receiver_id': service.providerId,
    'proposed_price_cents': offer?.cents ?? (service.price * 100).round(),
    if (offer != null && offer.message.isNotEmpty) 'message': offer.message,
  }, mapFailure: serviceRequestFailure);

  Future<List<Map<String, Object?>>> _get(
    String path,
    String accessToken, {
    Map<String, Object?>? query,
  }) async {
    try {
      final result = await _dio.get<Object?>(
        path,
        queryParameters: query,
        options: _options(accessToken),
      );
      final body = result.data;
      if (body is! List<Object?> ||
          body.any((row) => row is! Map<String, Object?>)) {
        throw const EcosystemFailure('The server returned an unexpected list.');
      }
      return _maps(body);
    } on DioException catch (error) {
      throw ecosystemApiFailure(error);
    }
  }

  Options _options(String accessToken) {
    if (_dio.options.baseUrl.isEmpty) {
      throw const EcosystemFailure(
        'The service catalog is unavailable on this build.',
      );
    }
    return Options(headers: {'Authorization': 'Bearer $accessToken'});
  }

  List<Map<String, Object?>> _maps(Object? value) => value is List<Object?>
      ? value.whereType<Map<String, Object?>>().toList()
      : const [];

  String? _string(Object? value) =>
      value is String && value.trim().isNotEmpty ? value.trim() : null;

  String _requiredString(Map<String, Object?> row, String key) =>
      _string(row[key]) ??
      (throw const EcosystemFailure(
        'The server returned incomplete catalog data.',
      ));

  int? _int(Object? value) => value is int ? value : null;

  String? _amount(Object? cents) =>
      cents is int ? (cents / 100).toStringAsFixed(2) : null;
}
