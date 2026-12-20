import 'package:dio/dio.dart';

import '../domain/ecosystem_repository.dart';

EcosystemFailure ecosystemApiFailure(
  DioException error, {
  String? checkBeforeRetry,
}) {
  final status = error.response?.statusCode;
  final type = error.type;
  final interrupted =
      type == DioExceptionType.connectionError ||
      type == DioExceptionType.sendTimeout ||
      type == DioExceptionType.receiveTimeout ||
      status == 408;
  if (checkBeforeRetry != null &&
      (interrupted || (status != null && status >= 500))) {
    final explanation = switch (type) {
      DioExceptionType.sendTimeout ||
      DioExceptionType.receiveTimeout => 'The request timed out.',
      DioExceptionType.connectionError => 'The connection was interrupted.',
      _ when status == 408 => 'The request timed out.',
      _ => 'The app did not receive a confirmation.',
    };
    return EcosystemFailure(
      '$explanation $checkBeforeRetry',
      kind: EcosystemFailureKind.unconfirmed,
    );
  }
  if (status == 408 ||
      (status == null &&
          const {
            DioExceptionType.connectionTimeout,
            DioExceptionType.sendTimeout,
            DioExceptionType.receiveTimeout,
          }.contains(type))) {
    return const EcosystemFailure(
      'This took longer than expected. '
      'Check your connection and try again.',
      kind: EcosystemFailureKind.timeout,
    );
  }
  if (status == null && type == DioExceptionType.connectionError) {
    return const EcosystemFailure(
      'Check your Wi-Fi or mobile data and try again.',
      kind: EcosystemFailureKind.connection,
    );
  }
  return switch (status ?? 0) {
    401 => const EcosystemFailure(
      'Sign in again to continue.',
      kind: EcosystemFailureKind.signIn,
    ),
    403 => const EcosystemFailure(
      'Your account does not have permission for this action.',
      kind: EcosystemFailureKind.access,
    ),
    409 => const EcosystemFailure(
      'Check your existing entries before trying again.',
      kind: EcosystemFailureKind.conflict,
    ),
    413 => const EcosystemFailure(
      'Your attachment is too large. Choose a smaller file.',
      kind: EcosystemFailureKind.validation,
    ),
    415 => const EcosystemFailure(
      'Choose a supported file type and try again.',
      kind: EcosystemFailureKind.validation,
    ),
    400 || 422 => _validationFailure(error.response?.data),
    429 => const EcosystemFailure(
      'Wait a moment before trying again.',
      kind: EcosystemFailureKind.rateLimit,
    ),
    >= 500 => const EcosystemFailure(
      'Please try again in a moment.',
      kind: EcosystemFailureKind.unavailable,
    ),
    _ => const EcosystemFailure(
      'Could not complete the request. Please try again.',
    ),
  };
}

EcosystemFailure _validationFailure(Object? body) {
  const labels = {
    'title': 'Job title',
    'name': 'Service name',
    'description': 'Description',
    'price': 'Price',
    'type': 'Service type',
    'category_id': 'Category',
    'category_ids': 'Category',
    'min_price_cents': 'Minimum budget',
    'max_price_cents': 'Maximum budget',
    'discount_percent': 'Discount',
    'payment_method': 'Payment method',
    'proposed_price_cents': 'Proposed price',
    'message': 'Message',
    'image': 'Image',
    'file': 'Image',
  };
  final detail = body is Map<String, Object?> ? body['detail'] : null;
  final fields = <String>{};
  for (final issue
      in (detail is List<Object?> ? detail : const <Object?>[])
          .whereType<Map<String, Object?>>()) {
    final location = issue['loc'];
    if (location is! List || location.firstOrNull != 'body') continue;
    for (final part in location.skip(1).whereType<String>()) {
      if (labels[part] case final label?) fields.add(label);
    }
  }
  return EcosystemFailure(
    fields.isEmpty
        ? 'Review the form and try again.'
        : 'Review these fields and try again: ${fields.join(', ')}.',
    kind: EcosystemFailureKind.validation,
  );
}

EcosystemFailure serviceRequestFailure(DioException error) {
  final status = error.response?.statusCode;
  final detail = _errorDetail(error);
  if (status == 403 && detail != null) {
    if (detail.startsWith('KYC verification required')) {
      return const EcosystemFailure(
        'Verify your identity in Profile & Settings before applying.',
        kind: EcosystemFailureKind.access,
      );
    }
    if (detail.startsWith('Email verification required')) {
      return const EcosystemFailure(
        'Verify your email address before applying.',
        kind: EcosystemFailureKind.access,
      );
    }
  }
  if (status == 400 || status == 409) {
    final message = switch (detail) {
      'You already have an active negotiation for this service.' =>
        'You already sent an offer for this service. '
            'Open Negotiations to see its status.',
      'You have an ongoing job for this service.' =>
        'You already have an ongoing job for this service. '
            'Check My Jobs for updates.',
      'You have an accepted negotiation that is pending '
          'escrow creation.' =>
        'Your earlier offer was accepted. '
            'Check Negotiations for the payment status '
            'before sending another request.',
      'You can only send another negotiation 24 hours '
          'after a rejection.' =>
        'You can send another offer 24 hours '
            'after the previous one was declined.',
      _ => null,
    };
    if (message != null) {
      return EcosystemFailure(message, kind: EcosystemFailureKind.conflict);
    }
  }
  if (status == 404) {
    return const EcosystemFailure(
      'This service is no longer available. '
      'Return to Ecosystem to browse other services.',
      kind: EcosystemFailureKind.access,
    );
  }
  return ecosystemApiFailure(
    error,
    checkBeforeRetry:
        'Your request may have been sent. '
        'Check Account → Negotiations before sending it again.',
  );
}

EcosystemFailure offerDecisionFailure(DioException error) {
  final status = error.response?.statusCode;
  switch (status) {
    case 402:
      return const EcosystemFailure(
        'The paying wallet cannot cover the agreed amount. '
        'Refresh offers to check the current status.',
        kind: EcosystemFailureKind.wallet,
        requiresRefresh: true,
      );
    case 404:
      return const EcosystemFailure(
        'This offer could not be found. Refresh to see the latest offers.',
        kind: EcosystemFailureKind.conflict,
        requiresRefresh: true,
      );
    case 409:
      return EcosystemFailure(
        _errorDetail(error) == 'An escrow already exists for this negotiation'
            ? 'This offer already has an escrow contract. '
                  'Refresh to check its status.'
            : 'This offer changed. Refresh to see its current status.',
        kind: EcosystemFailureKind.conflict,
        requiresRefresh: true,
      );
    case 400:
      return const EcosystemFailure(
        'The offer or its payment details could not be confirmed. '
        'Refresh to check its current status.',
        kind: EcosystemFailureKind.conflict,
        requiresRefresh: true,
      );
    case 403:
      return const EcosystemFailure(
        'Your account does not have permission to complete this action. '
        'Refresh to check the current offer status.',
        kind: EcosystemFailureKind.access,
        requiresRefresh: true,
      );
  }
  final failure = ecosystemApiFailure(
    error,
    checkBeforeRetry:
        'Your decision may have been saved. '
        'Refresh offers and check its status before trying again.',
  );
  return failure.kind == EcosystemFailureKind.unconfirmed
      ? EcosystemFailure(
          failure.message,
          kind: failure.kind,
          requiresRefresh: true,
        )
      : failure;
}

String? _errorDetail(DioException error) {
  final body = error.response?.data;
  return body is Map<String, Object?> && body['detail'] is String
      ? body['detail']! as String
      : null;
}
