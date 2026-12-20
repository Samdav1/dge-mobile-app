import 'package:dge_app/features/ecosystem/data/api_ecosystem_repository.dart';
import 'package:dge_app/features/ecosystem/domain/ecosystem_repository.dart';
import 'package:dge_app/features/workspace/data/workspace_api.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'rewrites service request conflicts and unconfirmed decisions',
    () async {
      final dio = Dio(BaseOptions(baseUrl: 'https://example.test/v1/'));
      addTearDown(dio.close);
      const service = CatalogService(
        id: 'garden',
        providerId: 'gardener',
        provider: 'Gardener',
        name: 'Gardening',
        description: '',
        price: 150,
        upvotes: 0,
        categoryIds: [],
        reviews: [],
      );
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (request, handler) {
            if (request.method == 'PATCH') {
              handler.reject(
                DioException(
                  requestOptions: request,
                  type: DioExceptionType.receiveTimeout,
                  message: 'Internal transport detail',
                ),
              );
              return;
            }
            handler.reject(
              DioException.badResponse(
                statusCode: 400,
                requestOptions: request,
                response: Response<Object?>(
                  requestOptions: request,
                  statusCode: 400,
                  data: {
                    'detail':
                        'You already have an active negotiation '
                        'for this service.',
                  },
                ),
              ),
            );
          },
        ),
      );
      await expectLater(
        ApiEcosystemRepository(dio).requestService('access', service),
        throwsA(
          isA<EcosystemFailure>()
              .having(
                (error) => error.kind,
                'kind',
                EcosystemFailureKind.conflict,
              )
              .having(
                (error) => error.message,
                'message',
                startsWith('You already sent an offer for this service.'),
              ),
        ),
      );
      await expectLater(
        WorkspaceApi(dio, 'access').decideNegotiation('offer', accept: false),
        throwsA(
          isA<EcosystemFailure>()
              .having(
                (error) => error.kind,
                'kind',
                EcosystemFailureKind.unconfirmed,
              )
              .having((error) => error.requiresRefresh, 'requiresRefresh', true)
              .having(
                (error) => error.message,
                'message',
                isNot(contains('Internal transport detail')),
              ),
        ),
      );
    },
  );

  test('filters submission errors and handles an unconfirmed save', () async {
    final dio = Dio(BaseOptions(baseUrl: 'https://example.test/v1/'));
    addTearDown(dio.close);
    final repository = ApiEcosystemRepository(dio);
    var type = DioExceptionType.badResponse;
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (request, handler) => handler.reject(
          DioException(
            requestOptions: request,
            type: type,
            response: type == DioExceptionType.badResponse
                ? Response<Object?>(
                    requestOptions: request,
                    statusCode: 422,
                    data: {
                      'detail': [
                        {
                          'loc': ['body', 'max_price_cents'],
                          'msg': 'Private schema and stack information',
                        },
                        {
                          'loc': ['body', 'internal_config'],
                          'msg': 'Private configuration',
                        },
                      ],
                    },
                  )
                : null,
          ),
        ),
      ),
    );
    Future<void> post() => repository.postJob('access', (
      title: 'Gardening request',
      description: 'A job description',
      categoryId: 'garden',
      minCents: 10000,
      maxCents: 15000,
    ));
    await expectLater(
      post(),
      throwsA(
        isA<EcosystemFailure>()
            .having(
              (error) => error.kind,
              'kind',
              EcosystemFailureKind.validation,
            )
            .having(
              (error) => error.message,
              'message',
              'Review these fields and try again: Maximum budget.',
            ),
      ),
    );
    type = DioExceptionType.receiveTimeout;
    await expectLater(
      post(),
      throwsA(
        isA<EcosystemFailure>()
            .having(
              (error) => error.kind,
              'kind',
              EcosystemFailureKind.unconfirmed,
            )
            .having(
              (error) => error.message,
              'message',
              contains('Check My Jobs → Posted'),
            ),
      ),
    );
    type = DioExceptionType.connectionTimeout;
    await expectLater(
      post(),
      throwsA(
        isA<EcosystemFailure>().having(
          (error) => error.kind,
          'kind',
          EcosystemFailureKind.timeout,
        ),
      ),
    );
  });

  test('keeps backend category icons and counts', () async {
    final dio = Dio(BaseOptions(baseUrl: 'https://example.test/v1/'));
    addTearDown(dio.close);
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (request, handler) => handler.resolve(
          Response<Object?>(
            requestOptions: request,
            data: [
              {
                'id': 'chef',
                'name': 'Personal Chef',
                'icon': '🍳',
                'service_count': 18,
              },
              {'id': 'moving', 'name': 'Moving', 'icon': 'Truck'},
            ],
          ),
        ),
      ),
    );
    final categories = await ApiEcosystemRepository(dio).categories('access');
    expect(categories.map((item) => item.icon), ['🍳', 'Truck']);
    expect(categories.first.count, 18);
  });

  test('filters approved services and submits a request in cents', () async {
    final dio = Dio(BaseOptions(baseUrl: 'https://example.test/v1/'));
    addTearDown(dio.close);
    final captured = <RequestOptions>[];
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          captured.add(options);
          handler.resolve(
            Response<Object?>(
              requestOptions: options,
              statusCode: 200,
              data: options.method == 'GET'
                  ? [
                      {
                        'id': 'service',
                        'user_id': 'provider',
                        'name': 'Home cleaning',
                        'username': 'cleaner',
                        'price': 180.50,
                        'upvotes': 12,
                        'categories': [
                          {'id': 'cleaning'},
                        ],
                        'portfolio': [
                          {
                            'reviews': [
                              {
                                'id': 'review',
                                'rating': 5,
                                'comment': 'On time',
                              },
                            ],
                          },
                        ],
                      },
                    ]
                  : {'id': 'request'},
            ),
          );
        },
      ),
    );
    final repository = ApiEcosystemRepository(dio);

    final services = await repository.services('access', (
      search: 'home',
      categoryId: 'cleaning',
      offset: 0,
      type: 'physical',
    ));
    final service = services.single;
    expect(service.categoryIds, ['cleaning']);
    expect(service.averageRating, 5);
    expect(captured.single.uri.path, '/v1/services/services/');
    expect(captured.single.headers['Authorization'], 'Bearer access');
    expect(captured.single.queryParameters, {
      'search': 'home',
      'category_id': 'cleaning',
      'type': 'physical',
      'status': 'approved',
      'offset': 0,
      'limit': 25,
    });

    await repository.requestService('access', service);
    final request = captured.last;
    expect(request.method, 'POST');
    expect(request.uri.path, '/v1/price_negotiation/');
    expect(request.data, {
      'service_id': 'service',
      'receiver_id': 'provider',
      'proposed_price_cents': 18050,
    });

    await repository.requestService(
      'access',
      service,
      offer: (cents: 17250, message: 'Can you do Friday?'),
    );
    expect(captured.last.data, {
      'service_id': 'service',
      'receiver_id': 'provider',
      'proposed_price_cents': 17250,
      'message': 'Can you do Friday?',
    });
  });
  test('filters and posts jobs and creates services as multipart', () async {
    final dio = Dio(BaseOptions(baseUrl: 'https://example.test/v1/'));
    addTearDown(dio.close);
    final requests = <RequestOptions>[];
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          requests.add(options);
          handler.resolve(
            Response<Object?>(
              requestOptions: options,
              statusCode: 200,
              data: options.path == 'media/upload/job-image'
                  ? {'url': '/static/posted_jobs/cover.png'}
                  : const <Object?>[],
            ),
          );
        },
      ),
    );
    final repository = ApiEcosystemRepository(dio);
    await repository.jobs('access', (
      search: 'chef',
      country: 'Nigeria',
      state: 'Lagos',
      city: '',
      categoryId: 'category',
      mine: false,
      nearMe: false,
    ));
    await repository.postJob(
      'access',
      (
        title: 'Private chef',
        description: 'Dinner for six',
        categoryId: 'category',
        minCents: 12000,
        maxCents: 14000,
      ),
      location: (country: 'Nigeria', state: 'Lagos', city: 'Ikeja'),
      paymentMethod: 'cash',
      imagePath: '/static/posted_jobs/cover.png',
    );
    await repository.saveService(
      'access',
      (
        name: 'Private chef',
        description: 'Dinner for six',
        price: 120.5,
        type: 'physical',
      ),
      categoryId: 'category',
      discountPercent: 12.5,
      keywords: 'dining, catering',
      image: (
        filename: 'service.png',
        mimeType: 'image/png',
        length: 3,
        openRead: () => Stream.value([1, 2, 3]),
      ),
    );

    await repository.bidOnJob('access', 'job', (
      serviceId: 'service',
      cents: 175050,
      message: 'Available Monday.',
    ));
    final coverPath = await repository.uploadJobImage('access', (
      filename: 'cover.png',
      mimeType: 'image/png',
      length: 3,
      openRead: () => Stream.value([1, 2, 3]),
    ));

    expect(requests[0].uri.path, '/v1/posted_jobs/');
    expect(requests[0].queryParameters, {
      'search': 'chef',
      'country': 'Nigeria',
      'state': 'Lagos',
      'category_id': 'category',
    });
    expect(requests[1].method, 'POST');
    expect(requests[1].data, {
      'title': 'Private chef',
      'description':
          'Dinner for six\n\n📍 Location: Ikeja, Lagos, Nigeria\n'
          '<!--job_location:'
          '{"country":"Nigeria","state":"Lagos","city":"Ikeja"}-->',
      'category_id': 'category',
      'min_price_cents': 12000,
      'max_price_cents': 14000,
      'payment_method': 'cash',
      'image': '/static/posted_jobs/cover.png',
    });
    expect(requests[2].uri.path, '/v1/services/services/');
    final serviceForm = requests[2].data as FormData;
    expect(Map.fromEntries(serviceForm.fields), {
      'name': 'Private chef',
      'description': 'Dinner for six',
      'price': '120.5',
      'service_type': 'physical',
      'category_ids': '["category"]',
      'discount': 'true',
      'discount_percent': '12.5',
      'meta_tags': 'dining, catering',
      'keywords': 'dining, catering',
    });
    final image = serviceForm.files.single;
    expect(image.key, 'image');
    expect(image.value.filename, 'service.png');
    expect(image.value.contentType.toString(), 'image/png');
    expect(await image.value.finalize().toList(), [
      [1, 2, 3],
    ]);
    expect(requests[3].uri.path, '/v1/price_negotiation/posted_job/job/bid');
    expect(requests[3].method, 'POST');
    expect(requests[3].data, {
      'service_id': 'service',
      'proposed_price_cents': 175050,
      'message': 'Available Monday.',
    });
    expect(coverPath, '/static/posted_jobs/cover.png');
    expect(requests[4].path, 'media/upload/job-image');
    final cover = (requests[4].data as FormData).files.single;
    expect(cover.key, 'file');
    expect(cover.value.filename, 'cover.png');
    expect(cover.value.contentType.toString(), 'image/png');
  });
  test('reads escrow identity and deliverables and posts a release', () async {
    final dio = Dio(BaseOptions(baseUrl: 'https://example.test/v1/'));
    addTearDown(dio.close);
    final requests = <RequestOptions>[];
    final escrow = {
      'id': 'contract',
      'status': 'held',
      'amount_cents': 12000,
      'created_at': '2026-11-05T08:00:00Z',
      'payer_wallet': {'user_id': 'client', 'currency': 'NGN'},
      'price_negotiation': {
        'initiator': {'id': 'client', 'username': 'samdav'},
      },
      'submissions': [
        {
          'id': 'latest',
          'created_at': '2026-11-07T12:00:00Z',
          'text': 'Delivered',
          'file_urls': ['https://files.example/work.zip', 'data:invalid'],
        },
        {'id': 'older', 'created_at': '2026-11-06T12:00:00Z'},
      ],
    };
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          requests.add(options);
          handler.resolve(
            Response<Object?>(
              requestOptions: options,
              data: options.path == 'users/me' ? {'id': 'client'} : escrow,
              statusCode: 200,
            ),
          );
        },
      ),
    );
    final repository = ApiEcosystemRepository(dio);
    final contract = await repository.contract('access', 'contract');
    expect(contract.payerId, await repository.currentUserId('access'));
    expect(contract.payerName, 'samdav');
    expect(contract.currency, 'NGN');
    expect(contract.submissions.first.id, 'latest');
    expect(contract.submissions.first.attachments.single.host, 'files.example');

    await repository.actOnContract('access', 'contract', EscrowAction.release);
    expect(requests.last.uri.path, '/v1/escrow/escrows/contract/release');
    expect(requests.last.method, 'POST');
    expect(requests.last.headers['Authorization'], 'Bearer access');
    await repository.actOnContract('access', 'contract', EscrowAction.dispute);
    expect(requests.last.uri.path, '/v1/escrow/escrows/contract/dispute');
    expect(requests.last.method, 'POST');
  });
}
