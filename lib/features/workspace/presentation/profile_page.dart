import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show FutureProviderFamily;
import 'package:material_ui/material_ui.dart';

import '../data/workspace_api.dart';
import 'workspace_ui.dart';
import 'workspace_upload.dart';
import 'hosted_kyc_button.dart';

final FutureProviderFamily<WorkspaceRow?, String> _profileData = FutureProvider
    .autoDispose
    .family<WorkspaceRow?, String>(
      (ref, path) => ref.watch(workspaceApiProvider).readOptional(path),
      retry: (_, _) => null,
    );

class WorkspaceProfile extends ConsumerStatefulWidget {
  const WorkspaceProfile({super.key});

  @override
  ConsumerState<WorkspaceProfile> createState() => _WorkspaceProfileState();
}

class _WorkspaceProfileState extends ConsumerState<WorkspaceProfile> {
  static const _fields = {
    'First name': 'first_name',
    'Last name': 'last_name',
    'Biography': 'bio',
    'Date of birth (YYYY-MM-DD)': 'date_of_birth',
    'Gender': 'gender',
    'Phone': 'phone',
    'Street address': 'address_line1',
    'Address line 2': 'address_line2',
    'City': 'city',
    'State / Region': 'state',
    'Postal code': 'postal_code',
    'Country': 'country',
  };
  static const _tabs = ['Profile', 'Portfolio', 'KYC', 'Driver'];
  static const _paths = [
    'profile/get_profile',
    'portfolio/get_user_portfolio',
    'kyc/get_user_kyc',
    'drivers/me',
  ];
  static const _portfolioFields = {
    'Title': 'title',
    'Description': 'description',
    'Category': 'category',
    'Visibility': 'visibility',
    'Website': 'website',
    'Facebook': 'facebook',
    'Twitter': 'twitter',
    'YouTube': 'youtube',
    'Instagram': 'instagram',
  };
  static const _driverFields = {
    'Vehicle type': 'vehicle_type',
    'Car name': 'car_name',
    'Car model': 'car_model',
    'Plate number': 'plate_number',
    'License number': 'license_number',
  };
  int _tab = 0;

  Future<void> _edit(WorkspaceRow? profile) async {
    final saved = await workspaceDrawer<bool>(
      context,
      WorkspaceForm(
        title: 'Edit Profile',
        fields: _fields.keys.toList(),
        choices: const {
          'Gender': ['male', 'female', 'other'],
        },
        initial: {
          for (final entry in _fields.entries)
            entry.key: field(profile, entry.value) ?? '',
        },
        submit: (values) async {
          final api = ref.read(workspaceApiProvider);
          final data = {
            for (final entry in _fields.entries)
              if (values[entry.key]!.isNotEmpty ||
                  (profile != null && field(profile, entry.value) != null))
                entry.value: values[entry.key]!,
          };
          final birthday = data['date_of_birth'];
          if (birthday != null && birthday.isNotEmpty) {
            final date = DateTime.tryParse(birthday);
            if (date == null ||
                date.toIso8601String().split('T').first != birthday ||
                date.isAfter(DateTime.now())) {
              throw const WorkspaceFailure(
                'Enter a valid birth date in YYYY-MM-DD format.',
              );
            }
          }
          if (data.isEmpty) {
            throw const WorkspaceFailure('Enter some profile details.');
          }
          await api.write(
            profile == null
                ? 'profile/create_profile'
                : 'profile/update_profile',
            method: profile == null ? 'POST' : 'PATCH',
            data: api.form(data),
          );
        },
      ),
    );
    if (mounted && saved == true) ref.invalidate(_profileData(_paths.first));
  }

  Future<void> _editWorkspaceRecord(
    WorkspaceRow? row, {
    required bool driver,
  }) async {
    final fields = driver ? _driverFields : _portfolioFields;
    final saved = await workspaceDrawer<bool>(
      context,
      WorkspaceForm(
        title: driver ? 'Driver Setup' : 'Edit Portfolio',
        fields: fields.keys.toList(),
        choices: driver
            ? const {
                'Vehicle type': ['car', 'van', 'truck', 'bike', 'tricycle'],
              }
            : const {
                'Visibility': ['public', 'private'],
              },
        initial: {
          for (final entry in fields.entries)
            entry.key:
                field(row, entry.value) ??
                switch (entry.key) {
                  'Vehicle type' => 'car',
                  'Visibility' => 'public',
                  _ => '',
                },
        },
        submit: (values) async {
          final requiredLabels = driver
              ? ['Car name', 'Car model', 'Plate number', 'Vehicle type']
              : ['Title', 'Visibility'];
          if (requiredLabels.any((label) => values[label]!.isEmpty)) {
            throw const WorkspaceFailure('Fill in the required details.');
          }
          if (!driver) {
            for (final label in [
              'Website',
              'Facebook',
              'Twitter',
              'YouTube',
              'Instagram',
            ]) {
              final value = values[label]!;
              if (value.isEmpty) continue;
              final url = Uri.tryParse(value);
              if (url == null ||
                  url.scheme != 'https' ||
                  url.host.isEmpty ||
                  url.userInfo.isNotEmpty) {
                throw WorkspaceFailure('Enter a valid HTTPS URL for $label.');
              }
            }
          }
          final path = driver
              ? 'drivers/'
              : row == null
              ? 'portfolio/create_user_portfolio'
              : 'portfolio/update_user_portfolio';
          await ref
              .read(workspaceApiProvider)
              .write(
                path,
                method: row == null ? 'POST' : 'PATCH',
                data: {
                  for (final entry in fields.entries)
                    if (values[entry.key]!.isNotEmpty ||
                        field(row, entry.value) != null)
                      entry.value: values[entry.key]!.isEmpty
                          ? null
                          : values[entry.key],
                },
              );
        },
      ),
    );
    if (mounted && saved == true) {
      ref.invalidate(_profileData(_paths[driver ? 3 : 1]));
    }
  }

  Future<void> _upload(
    WorkspaceUploadKind kind,
    String path, {
    String? recordId,
  }) async {
    final saved = await workspaceDrawer<bool>(
      context,
      WorkspaceUpload(kind: kind, recordId: recordId),
    );
    if (mounted && saved == true) {
      ref.invalidate(_profileData(path));
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('File uploaded.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = _profileData(_paths[_tab]);
    return WorkspacePage(
      title: 'Profile & Settings',
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Wrap(
            spacing: 6,
            children: [
              for (final (index, label) in _tabs.indexed)
                ChoiceChip(
                  label: Text(label),
                  selected: _tab == index,
                  onSelected: (_) => setState(() => _tab = index),
                ),
            ],
          ),
          const SizedBox(height: 12),
          ref
              .watch(provider)
              .when(
                loading: () => const LinearProgressIndicator(),
                error: (error, _) =>
                    WorkspaceError(error, () => ref.invalidate(provider)),
                data: (row) {
                  final labels = switch (_tab) {
                    0 => _fields,
                    1 => _portfolioFields,
                    2 => const {
                      'Verification status': 'status',
                      'Verification provider': 'kyc_provider',
                      'Review feedback': 'rejection_reason',
                    },
                    _ => const {'Status': 'status', ..._driverFields},
                  };
                  return Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            _tabs[_tab],
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                          if (row == null)
                            Text('No ${_tabs[_tab].toLowerCase()} record yet.'),
                          for (final entry in labels.entries)
                            if (field(row, entry.value) case final value?)
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                title: Text(entry.key),
                                subtitle: Text(value),
                              ),
                          if (_tab == 0 && row != null)
                            ListTile(
                              contentPadding: EdgeInsets.zero,
                              leading: const CircleAvatar(
                                child: Icon(Icons.person_outline),
                              ),
                              title: const Text('Profile Photo'),
                              trailing: const Icon(Icons.edit_outlined),
                              onTap: () => _upload(
                                WorkspaceUploadKind.avatar,
                                _paths.first,
                              ),
                            ),
                          if (_tab == 0)
                            FilledButton(
                              onPressed: () => _edit(row),
                              child: const Text('Edit Profile'),
                            ),
                          if (_tab == 1 || _tab == 3)
                            FilledButton(
                              onPressed: () =>
                                  _editWorkspaceRecord(row, driver: _tab == 3),
                              child: Text(
                                _tab == 3 ? 'Driver Setup' : 'Edit Portfolio',
                              ),
                            ),
                          if (_tab == 2) ...[
                            if (field(row, 'status') != 'verified')
                              HostedKycButton(
                                onRefresh: () =>
                                    ref.invalidate(_profileData(_paths[2])),
                              ),
                            if (row == null ||
                                const {
                                  'unverified',
                                  'rejected',
                                }.contains(field(row, 'status')))
                              OutlinedButton(
                                onPressed: () => _upload(
                                  WorkspaceUploadKind.identity,
                                  _paths[2],
                                ),
                                child: const Text('Submit Document for Review'),
                              ),
                          ],
                          if (_tab == 1 && row != null) ...[
                            if (row['media_files']
                                case final List<Object?> media)
                              for (final item
                                  in media.whereType<WorkspaceRow>())
                                ListTile(
                                  leading: const Icon(
                                    Icons.perm_media_outlined,
                                  ),
                                  title: Text(
                                    workspaceStatus(field(item, 'media_type')),
                                  ),
                                  subtitle: Text(
                                    item['processed'] == true
                                        ? 'Ready'
                                        : 'Processing',
                                  ),
                                ),
                            if (field(row, 'id') case final id?)
                              OutlinedButton(
                                onPressed: () => _upload(
                                  WorkspaceUploadKind.portfolio,
                                  _paths[1],
                                  recordId: id,
                                ),
                                child: const Text('Upload Portfolio Media'),
                              ),
                          ],
                          if (_tab == 3 && row != null) ...[
                            OutlinedButton(
                              onPressed: () => _upload(
                                WorkspaceUploadKind.vehicle,
                                _paths[3],
                              ),
                              child: const Text('Upload Vehicle Photo'),
                            ),
                            OutlinedButton(
                              onPressed: () => _upload(
                                WorkspaceUploadKind.license,
                                _paths[3],
                              ),
                              child: const Text('Upload Driver’s License'),
                            ),
                          ],
                        ],
                      ),
                    ),
                  );
                },
              ),
        ],
      ),
    );
  }
}
