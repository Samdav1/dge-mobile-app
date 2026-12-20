import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show FutureProviderFamily;
import 'package:material_ui/material_ui.dart';

import '../../../core/widgets/dge_input.dart';
import '../../../core/widgets/button_loading_label.dart';
import '../../../core/widgets/dge_app_bar.dart';
import '../../../core/widgets/dge_bottom_sheet.dart';
import '../../auth/presentation/email_verification.dart';
import '../data/workspace_api.dart';
import 'hosted_kyc_button.dart';
import 'settings_ui.dart';
import 'workspace_ui.dart';
import 'workspace_upload.dart';

final FutureProviderFamily<WorkspaceRow?, String> _profileData = FutureProvider
    .autoDispose
    .family<WorkspaceRow?, String>(
      (ref, path) => ref.watch(workspaceApiProvider).readOptional(path),
      retry: (_, _) => null,
    );

enum _SettingsTab {
  profile(
    'Profile',
    Icons.person_outline,
    'profile/get_profile',
    'Save Changes',
  ),
  portfolio(
    'Portfolio',
    Icons.work_outline,
    'portfolio/get_user_portfolio',
    'Update Portfolio',
  ),
  kyc(
    'KYC',
    Icons.verified_user_outlined,
    'kyc/get_user_kyc',
    'Continue to Driver Settings',
  ),
  driver(
    'Driver',
    Icons.directions_car_outlined,
    'drivers/me',
    'Save Driver Profile',
  );

  _SettingsTab(this.label, this.icon, this.path, this.action);

  final String label;
  final IconData icon;
  final String path;
  final String action;
}

const _personalFields = [
  'first_name',
  'last_name',
  'bio',
  'date_of_birth',
  'gender',
];
const _addressFields = [
  'phone',
  'address_line1',
  'address_line2',
  'city',
  'state',
  'postal_code',
  'country',
];
const _links = ['website', 'facebook', 'twitter', 'youtube', 'instagram'];
const List<String> _portfolioFields = [
  'title',
  'category',
  'description',
  'visibility',
  ..._links,
];
const _driverFields = [
  'license_number',
  'vehicle_type',
  'car_name',
  'car_model',
  'plate_number',
];

class WorkspaceProfile extends ConsumerStatefulWidget {
  const WorkspaceProfile({
    this.navigation,
    this.onBookRide,
    this.onNotifications,
    super.key,
  });

  final Widget? navigation;
  final VoidCallback? onBookRide;
  final VoidCallback? onNotifications;

  @override
  ConsumerState<WorkspaceProfile> createState() => _WorkspaceProfileState();
}

class _WorkspaceProfileState extends ConsumerState<WorkspaceProfile> {
  _SettingsTab _tab = _SettingsTab.profile;

  Future<void> _upload(
    _SettingsTab tab,
    WorkspaceUploadKind kind, {
    String? recordId,
    PortfolioMediaKind? mediaKind,
  }) async {
    final portfolio = kind == WorkspaceUploadKind.portfolio;
    final saved = await showDgeBottomSheet<bool>(
      context: context,
      isDismissible: !portfolio,
      enableDrag: !portfolio,
      showDragHandle: !portfolio,
      builder: (_) => WorkspaceUpload(
        kind: kind,
        recordId: recordId,
        portfolioMediaKind: mediaKind,
      ),
    );
    if (!mounted || saved != true) return;
    ref.invalidate(_profileData(tab.path));
    if (!portfolio) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('File uploaded.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = _profileData(_tab.path);
    final theme = Theme.of(context);
    return SettingsScaffold(
      title: 'Profile & Settings',
      navigation: widget.navigation,
      onBookRide: widget.onBookRide,
      onNotifications: widget.onNotifications,
      body: SafeArea(
        bottom: widget.navigation == null,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (widget.onBookRide != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 4),
                child: Text(
                  'Profile & Settings',
                  style: theme.textTheme.headlineSmall,
                ),
              ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                spacing: 6,
                children: [
                  for (final tab in _SettingsTab.values)
                    _ProfileTabChip(
                      tab: tab,
                      selected: _tab == tab,
                      onSelected: () => setState(() => _tab = tab),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            Expanded(
              child: ref
                  .watch(provider)
                  .when(
                    loading: () =>
                        const Center(child: CircularProgressIndicator()),
                    error: (error, _) =>
                        WorkspaceError(error, () => ref.invalidate(provider)),
                    data: (row) => _tab == _SettingsTab.kyc
                        ? _KycSettings(
                            row: row,
                            onRefresh: () async {
                              ref.invalidate(provider);
                              try {
                                await ref.read(provider.future);
                              } on WorkspaceFailure {
                                // The provider shows retry feedback.
                              }
                            },
                            onUpload: () => _upload(
                              _SettingsTab.kyc,
                              WorkspaceUploadKind.identity,
                            ),
                            onContinue: () =>
                                setState(() => _tab = _SettingsTab.driver),
                          )
                        : _SettingsEditor(
                            key: ValueKey(_tab),
                            tab: _tab,
                            row: row,
                            onSaved: () => ref.invalidate(provider),
                            onUpload: _upload,
                          ),
                  ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ProfileTabChip extends StatelessWidget {
  const _ProfileTabChip({
    required this.tab,
    required this.selected,
    required this.onSelected,
  });

  final _SettingsTab tab;
  final bool selected;
  final VoidCallback onSelected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = settingsDark(context);
    final accent = dark ? const Color(0xFFF5DB93) : const Color(0xFF5F4108);
    final foreground = selected ? accent : theme.colorScheme.onSurfaceVariant;
    return ChoiceChip(
      label: Text(tab.label),
      labelStyle: theme.textTheme.labelLarge?.copyWith(
        color: foreground,
        fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
      ),
      avatar: Icon(tab.icon, size: 16, color: foreground),
      showCheckmark: false,
      selected: selected,
      selectedColor: dark ? const Color(0xFF3E2F17) : const Color(0xFFF7E8BB),
      backgroundColor: settingsSurface(context),
      side: BorderSide(
        color: selected ? dgeGold : settingsBorder(context),
        width: selected ? 1.25 : 1,
      ),
      shape: const StadiumBorder(),
      onSelected: (_) => onSelected(),
    );
  }
}

typedef _Upload = Future<void> Function(
  _SettingsTab tab,
  WorkspaceUploadKind kind, {
  String? recordId,
  PortfolioMediaKind? mediaKind,
});

class _SettingsEditor extends ConsumerStatefulWidget {
  const _SettingsEditor({
    required this.tab,
    required this.row,
    required this.onSaved,
    required this.onUpload,
    super.key,
  });

  final _SettingsTab tab;
  final WorkspaceRow? row;
  final VoidCallback onSaved;
  final _Upload onUpload;

  @override
  ConsumerState<_SettingsEditor> createState() => _SettingsEditorState();
}

class _SettingsEditorState extends ConsumerState<_SettingsEditor> {
  late final Map<String, TextEditingController> _controllers = {
    for (final key in switch (widget.tab) {
      _SettingsTab.profile => [..._personalFields, ..._addressFields],
      _SettingsTab.portfolio => _portfolioFields,
      _SettingsTab.driver => _driverFields,
      _SettingsTab.kyc => const <String>[],
    })
      key: TextEditingController(text: _initial(widget.row, key)),
  };
  bool _busy = false;
  String? _error;

  static String _initial(WorkspaceRow? row, String key) =>
      field(row, key) ??
      switch (key) {
        'visibility' => 'public',
        'vehicle_type' => 'car',
        _ => '',
      };

  @override
  void didUpdateWidget(_SettingsEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    for (final entry in _controllers.entries) {
      final original = _initial(oldWidget.row, entry.key);
      final current = _initial(widget.row, entry.key);
      if (entry.value.text == original && original != current) {
        entry.value.text = current;
      }
    }
  }

  @override
  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final values = {
        for (final entry in _controllers.entries)
          entry.key: entry.value.text.trim(),
      };
      final tab = widget.tab;
      final api = ref.read(workspaceApiProvider);
      final creating = widget.row == null;
      final data = <String, Object?>{
        for (final entry in values.entries)
          if (entry.value.isNotEmpty || field(widget.row, entry.key) != null)
            entry.key: entry.value.isNotEmpty || tab == _SettingsTab.profile
                ? entry.value
                : null,
      };
      if (tab == _SettingsTab.profile) {
        final birthday = values['date_of_birth']!;
        if (birthday.isNotEmpty) {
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
          creating ? 'profile/create_profile' : 'profile/update_profile',
          method: creating ? 'POST' : 'PATCH',
          data: api.form(data.cast<String, String>()),
        );
      } else {
        final requiredFields = tab == _SettingsTab.driver
            ? ['car_name', 'car_model', 'plate_number', 'vehicle_type']
            : ['title', 'visibility'];
        if (requiredFields.any((key) => values[key]!.isEmpty)) {
          throw const WorkspaceFailure('Fill in the required details.');
        }
        if (tab == _SettingsTab.portfolio) {
          for (final key in _links) {
            final value = values[key]!;
            if (value.isEmpty) continue;
            final url = Uri.tryParse(value);
            if (url == null ||
                url.scheme != 'https' ||
                url.host.isEmpty ||
                url.userInfo.isNotEmpty) {
              throw WorkspaceFailure(
                'Enter a valid HTTPS URL for ${workspaceStatus(key)}.',
              );
            }
          }
        }
        await api.write(
          tab == _SettingsTab.driver
              ? 'drivers/'
              : creating
              ? 'portfolio/create_user_portfolio'
              : 'portfolio/update_user_portfolio',
          method: creating ? 'POST' : 'PATCH',
          data: data,
        );
      }
      if (!mounted) return;
      widget.onSaved();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${tab.label} saved.'),
          behavior: SnackBarBehavior.floating,
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 72),
        ),
      );
    } on WorkspaceFailure catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _chooseBirthday() async {
    final today = DateUtils.dateOnly(DateTime.now());
    final controller = _controllers['date_of_birth']!;
    final current = DateTime.tryParse(controller.text);
    final first = DateTime(1900);
    final picked = await showDatePicker(
      context: context,
      firstDate: first,
      lastDate: today,
      initialDate:
          current != null && !current.isBefore(first) && !current.isAfter(today)
          ? current
          : DateTime(today.year - 18, today.month, today.day),
    );
    if (mounted && picked != null) {
      controller.text = picked.toIso8601String().split('T').first;
    }
  }

  Widget _field(
    String key,
    String label, {
    String? hint,
    int lines = 1,
    List<String>? choices,
    TextInputType? keyboard,
    Widget? icon,
  }) {
    final controller = _controllers[key]!;
    if (choices == null) {
      return DgeInput(
        label: label,
        hint: hint,
        controller: controller,
        maxLines: lines,
        enabled: !_busy,
        keyboardType: keyboard,
        suffixIcon: icon,
      );
    }
    return DropdownButtonFormField<String>(
      key: ValueKey((key, _initial(widget.row, key))),
      initialValue: controller.text,
      isExpanded: true,
      decoration: dgeSelectDecoration(context, label: label, hint: hint),
      items: [
        for (final option in {'', ...choices, controller.text})
          DropdownMenuItem(
            value: option,
            child: Text(
              option.isEmpty ? hint ?? label : workspaceStatus(option),
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
      onChanged: _busy ? null : (value) => controller.text = value ?? '',
    );
  }

  Widget _pair(Widget left, Widget right) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 252 ||
            MediaQuery.textScalerOf(context).scale(14) > 20) {
          return Column(spacing: 12, children: [left, right]);
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 10,
          children: [
            Expanded(child: left),
            Expanded(child: right),
          ],
        );
      },
    );
  }

  Widget _section(Widget heading, List<Widget> children) => SettingsCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [heading, ...children],
    ),
  );

  Uri? _imageUrl(String? value, String directory) {
    if (value == null) return null;
    final image = Uri.tryParse(value);
    if (image == null || image.userInfo.isNotEmpty) return null;
    if (image.scheme == 'https' && image.host.isNotEmpty) return image;
    if (image.hasScheme ||
        image.hasAuthority ||
        !RegExp('^/static/$directory/[a-zA-Z0-9_-]+[.][a-zA-Z0-9]+\$')
            .hasMatch(image.path)) {
      return null;
    }
    final base = Uri.tryParse(ref.read(workspaceApiProvider).apiBaseUrl);
    if (base == null || base.host.isEmpty) return null;
    return base.resolve(image.path);
  }

  List<Widget> _profile() {
    final row = widget.row;
    final photo = _imageUrl(field(row, 'avatar_url'), 'avatars');
    final name = [
      'first_name',
      'last_name',
    ].map((key) => field(row, key)).nonNulls.join(' ');
    final location = [
      'city',
      'state',
      'country',
    ].map((key) => field(row, key)).nonNulls.toSet().join(', ');
    final completionFields = [
      ..._personalFields,
      'phone',
      'city',
      'avatar_url',
    ];
    final completed = completionFields
        .where((key) => field(row, key) != null)
        .length;
    final completion = (completed * 100 / completionFields.length).round();
    return [
      const EmailVerificationStatusCard(),
      DecoratedBox(
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [Color(0xFF181818), Color(0xFF272216)],
          ),
          border: Border.all(color: dgeGold.withValues(alpha: .30)),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            spacing: 12,
            children: [
              Stack(
                alignment: AlignmentDirectional.bottomEnd,
                children: [
                  CircleAvatar(
                    radius: 26,
                    backgroundColor: const Color(0xFF3B3627),
                    foregroundColor: Colors.white,
                    child: photo == null
                        ? const Icon(Icons.person_outline)
                        : ClipOval(
                            child: Image.network(
                              photo.toString(),
                              width: 52,
                              height: 52,
                              fit: BoxFit.cover,
                              cacheWidth: 128,
                              errorBuilder: (_, _, _) =>
                                  const Icon(Icons.person_outline),
                            ),
                          ),
                  ),
                  if (row != null)
                    IconButton.filled(
                      tooltip: 'Change profile photo',
                      onPressed: _busy
                          ? null
                          : () => widget.onUpload(
                              widget.tab,
                              WorkspaceUploadKind.avatar,
                            ),
                      style: IconButton.styleFrom(
                        backgroundColor: dgeGold,
                        foregroundColor: Colors.white,
                        minimumSize: const Size.square(32),
                        padding: EdgeInsets.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      icon: const Icon(Icons.photo_camera_outlined, size: 15),
                    ),
                ],
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 5,
                  children: [
                    Text(
                      name.isEmpty ? 'Your Profile' : name,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      location.isEmpty ? 'Location not set' : location,
                      style: const TextStyle(color: Color(0xFFD5D1C9)),
                    ),
                    if (field(row, 'bio') case final bio?)
                      Text(
                        bio,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Color(0xFFD5D1C9)),
                      ),
                  ],
                ),
              ),
              _Tag('$completion% setup', color: const Color(0xFFF3D786)),
            ],
          ),
        ),
      ),
      _section(
        const SettingsSectionHeading(
          Icons.person_outline,
          'Personal Details',
          'Your basic information',
        ),
        [
          _pair(
            _field('first_name', 'First name'),
            _field('last_name', 'Last name'),
          ),
          _field(
            'bio',
            'Biography',
            hint: 'Write a short bio about yourself',
            lines: 3,
          ),
          _pair(
            _field(
              'date_of_birth',
              'Date of birth',
              hint: 'YYYY-MM-DD',
              icon: IconButton(
                tooltip: 'Choose date of birth',
                onPressed: _busy ? null : _chooseBirthday,
                icon: const Icon(Icons.calendar_today_outlined, size: 16),
              ),
            ),
            _field(
              'gender',
              'Gender',
              hint: 'Select gender',
              choices: const ['male', 'female', 'other'],
            ),
          ),
        ],
      ),
      _section(
        const SettingsSectionHeading(
          Icons.place_outlined,
          'Contact & Address',
          'Manage your contact information and location',
        ),
        [
          _field('phone', 'Phone', keyboard: TextInputType.phone),
          _field('address_line1', 'Street address'),
          _field('address_line2', 'Address line 2'),
          _pair(_field('city', 'City'), _field('state', 'State / Region')),
          _pair(
            _field('postal_code', 'Postal code'),
            _field('country', 'Country'),
          ),
        ],
      ),
    ];
  }

  List<Widget> _portfolio() {
    final media = switch (widget.row?['media_files']) {
      final List<Object?> rows => rows.whereType<WorkspaceRow>().toList(),
      _ => const <WorkspaceRow>[],
    };
    final photos = media
        .where((row) => (field(row, 'media_type') ?? '').startsWith('image'))
        .toList();
    final videos = media
        .where((row) => (field(row, 'media_type') ?? '').startsWith('video'))
        .toList();
    final recordId = field(widget.row, 'id');
    return [
      _section(
        const SettingsSectionHeading(
          Icons.work_outline,
          'Portfolio',
          'Update your public showcase and profession',
        ),
        [
          _field('title', 'Profession *', hint: 'Portfolio title'),
          _field(
            'category',
            'Category',
            hint: 'Select category',
            choices: const [
              'technology',
              'design',
              'marketing',
              'writing',
              'consulting',
              'other',
            ],
          ),
          _field(
            'description',
            'Description',
            hint: 'Describe your work',
            lines: 3,
          ),
        ],
      ),
      for (final (kind, title, entries, icon) in [
        (
          PortfolioMediaKind.photo,
          'Recent Work Pictures',
          photos,
          Icons.photo_outlined,
        ),
        (
          PortfolioMediaKind.video,
          'Recent Work Videos',
          videos,
          Icons.videocam_outlined,
        ),
      ])
        _section(
          Row(
            spacing: 8,
            children: [
              Expanded(
                child: Text(
                  title,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
              _Tag('${entries.length} / 3'),
            ],
          ),
          [
            if (recordId == null)
              const Text('Save your portfolio to add media.'),
            Row(
              spacing: 8,
              children: [
                for (var index = 0; index < 3; index++)
                  Expanded(
                    child: _MediaTile(
                      icon: icon,
                      image: index < entries.length
                          ? _imageUrl(
                              field(entries[index], 'thumbnail_s3_key') ??
                                  (kind == PortfolioMediaKind.photo
                                      ? field(entries[index], 's3_key')
                                      : null),
                              'portfolio',
                            )
                          : null,
                      label: index < entries.length
                          ? (entries[index]['processed'] == true
                                ? 'Ready'
                                : 'Processing')
                          : index == entries.length && recordId != null
                          ? 'Upload'
                          : 'Empty',
                      onTap:
                          !_busy && recordId != null && index == entries.length
                          ? () => widget.onUpload(
                              widget.tab,
                              WorkspaceUploadKind.portfolio,
                              recordId: recordId,
                              mediaKind: kind,
                            )
                          : null,
                    ),
                  ),
              ],
            ),
          ],
        ),
      _section(
        const SettingsSectionHeading(
          Icons.language,
          'Visibility & Links',
          'Choose how people find your work',
        ),
        [
          _field(
            'visibility',
            'Visibility',
            choices: const ['public', 'private'],
          ),
          for (final link in _links)
            _field(
              link,
              workspaceStatus(link),
              hint: 'https://',
              keyboard: TextInputType.url,
            ),
        ],
      ),
    ];
  }

  List<Widget> _driver() {
    final row = widget.row;
    final status = field(row, 'license_status') ?? field(row, 'status');
    final verified = status == 'verified';
    final rides = row?['total_rides'];
    final completed = row?['successful_rides'];
    final rating = row?['rating'];
    return [
      _StatusCallout(
        title: row == null
            ? 'Set up your driver profile'
            : 'Driver status · ${workspaceStatus(status)}',
        text: verified
            ? 'Your driver’s license has been verified.'
            : field(row, 'license_rejection_reason') ??
                  'Manage your vehicle and license documents.',
        positive: verified,
        icon: Icons.verified_user_outlined,
      ),
      if (row != null)
        Row(
          spacing: 8,
          children: [
            for (final (icon, label, value) in [
              (
                Icons.star_outline,
                rating is num ? 'Rating' : 'Rank',
                rating is num
                    ? rating.toStringAsFixed(1)
                    : workspaceStatus(field(row, 'rank')),
              ),
              (
                Icons.trending_up,
                'Completion',
                rides is num && rides > 0 && completed is num
                    ? '${(completed / rides * 100).round()}%'
                    : '—',
              ),
              (
                Icons.shield_outlined,
                'Status',
                workspaceStatus(field(row, 'status')),
              ),
            ])
              Expanded(
                child: SettingsCard(
                  child: Column(
                    spacing: 4,
                    children: [
                      Icon(icon, color: dgeGold, size: 18),
                      Text(
                        label,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.labelSmall,
                      ),
                      Text(
                        value,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      _section(
        const SettingsSectionHeading(
          Icons.directions_car_outlined,
          'Vehicle & License Information',
          'Update your vehicle and driver details',
        ),
        [
          if (row != null)
            Row(
              spacing: 8,
              children: [
                for (final (key, label, kind, icon) in [
                  (
                    'car_picture_url',
                    'Vehicle Photo',
                    WorkspaceUploadKind.vehicle,
                    Icons.directions_car_outlined,
                  ),
                  (
                    'license_picture_url',
                    'License Card',
                    WorkspaceUploadKind.license,
                    Icons.badge_outlined,
                  ),
                ])
                  Expanded(
                    child: _MediaTile(
                      icon: field(row, key) != null
                          ? Icons.check_circle_outline
                          : icon,
                      label: label,
                      subtitle: field(row, key) != null
                          ? 'Tap to update'
                          : 'Tap to upload',
                      onTap: _busy
                          ? null
                          : () => widget.onUpload(widget.tab, kind),
                    ),
                  ),
              ],
            ),
          _field('license_number', 'Driver’s license number'),
          _field(
            'vehicle_type',
            'Vehicle type',
            choices: const ['car', 'van', 'truck', 'bike', 'tricycle'],
          ),
          _pair(
            _field('car_name', 'Car name *'),
            _field('car_model', 'Car model *'),
          ),
          _field('plate_number', 'Plate number *'),
        ],
      ),
    ];
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Expanded(
        child: ListView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
          children: [
            for (final item in switch (widget.tab) {
              _SettingsTab.profile => _profile(),
              _SettingsTab.portfolio => _portfolio(),
              _SettingsTab.driver => _driver(),
              _SettingsTab.kyc => const <Widget>[],
            })
              Padding(padding: const EdgeInsets.only(bottom: 12), child: item),
          ],
        ),
      ),
      if (_error case final error?)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Semantics(
            liveRegion: true,
            child: Text(
              error,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        ),
      SettingsFooter(
        child: FilledButton(
          style: settingsGoldButton(busy: _busy),
          onPressed: _busy ? null : _save,
          child: ButtonLoadingLabel(
            loading: _busy,
            label: widget.tab.action,
            icon: Icons.check_rounded,
          ),
        ),
      ),
    ],
  );
}

class _KycSettings extends StatefulWidget {
  const _KycSettings({
    required this.row,
    required this.onRefresh,
    required this.onUpload,
    required this.onContinue,
  });

  final WorkspaceRow? row;
  final Future<void> Function() onRefresh;
  final VoidCallback onUpload;
  final VoidCallback onContinue;

  @override
  State<_KycSettings> createState() => _KycSettingsState();
}

class _KycSettingsState extends State<_KycSettings> {
  bool _checking = false;

  Future<void> _checkStatus() async {
    setState(() => _checking = true);
    try {
      await widget.onRefresh();
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final row = widget.row;
    final status = field(row, 'status') ?? 'unverified';
    final verified = status == 'verified';
    final theme = Theme.of(context);
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            children: [
              Text(
                'KYC Identity Verification',
                style: theme.textTheme.titleMedium,
              ),
              const SizedBox(height: 4),
              const Text('Verify your identity to unlock account features.'),
              const SizedBox(height: 12),
              _StatusCallout(
                title: 'Status · ${workspaceStatus(status)}',
                text: switch (status) {
                  'verified' => 'Your identity has been verified successfully.',
                  'pending' => 'Your verification is under review.',
                  'rejected' =>
                    field(row, 'rejection_reason') ??
                        'Review your details and try again.',
                  _ => 'Complete identity verification to continue.',
                },
                positive: verified,
                icon: Icons.verified_user_outlined,
                action: OutlinedButton(
                  onPressed: _checking ? null : _checkStatus,
                  child: ButtonLoadingLabel(
                    loading: _checking,
                    filled: false,
                    label: 'Check Status',
                    icon: Icons.refresh,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              if (row != null)
                SettingsCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 10,
                    children: [
                      const SettingsSectionHeading(
                        Icons.fact_check_outlined,
                        'Verification Details',
                        'Your verification provider and references',
                      ),
                      if (field(row, 'kyc_provider') case final provider?)
                        Text('KYC Provider · ${provider.toUpperCase()}'),
                      for (final (label, value) in [
                        (
                          'Applicant / Verification ID',
                          field(row, 'sumsub_applicant_id') ??
                              field(row, 'metamap_verification_id'),
                        ),
                        (
                          'Inspection / Flow ID',
                          field(row, 'sumsub_inspection_id') ??
                              field(row, 'metamap_flow_id'),
                        ),
                      ])
                        if (value != null)
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(label, style: theme.textTheme.labelMedium),
                              ListTile(
                                tileColor: settingsCanvas(context),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                title: Text(
                                  value,
                                  overflow: TextOverflow.ellipsis,
                                  maxLines: 1,
                                ),
                                trailing: IconButton(
                                  tooltip: 'Copy $label',
                                  icon: const Icon(
                                    Icons.copy_outlined,
                                    size: 18,
                                  ),
                                  onPressed: () async {
                                    await Clipboard.setData(
                                      ClipboardData(text: value),
                                    );
                                    if (!context.mounted) return;
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                        content: Text('Reference copied.'),
                                      ),
                                    );
                                  },
                                ),
                              ),
                            ],
                          ),
                    ],
                  ),
                ),
              if (!verified) ...[
                const SizedBox(height: 12),
                HostedKycButton(onRefresh: widget.onRefresh),
                if (status == 'unverified' || status == 'rejected')
                  OutlinedButton(
                    onPressed: widget.onUpload,
                    child: const Text('Submit Document for Review'),
                  ),
              ],
            ],
          ),
        ),
        if (verified)
          SettingsFooter(
            child: FilledButton.icon(
              style: settingsGoldButton(),
              onPressed: widget.onContinue,
              iconAlignment: IconAlignment.end,
              icon: const Icon(Icons.arrow_forward_rounded, size: 18),
              label: Text(_SettingsTab.kyc.action),
            ),
          ),
      ],
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag(this.label, {this.color});
  final String label;
  final Color? color;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: ShapeDecoration(
      shape: const StadiumBorder(),
      color: dgeGold.withValues(alpha: .15),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color:
              color ??
              (settingsDark(context)
                  ? const Color(0xFFF3D786)
                  : const Color(0xFF76570D)),
        ),
      ),
    ),
  );
}

class _StatusCallout extends StatelessWidget {
  const _StatusCallout({
    required this.title,
    required this.text,
    required this.positive,
    required this.icon,
    this.action,
  });

  final String title;
  final String text;
  final bool positive;
  final IconData icon;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = settingsDark(context);
    final tint = positive ? const Color(0xFF11A66C) : dgeGold;
    final ink = positive
        ? (dark ? const Color(0xFF72E3B8) : const Color(0xFF086044))
        : (dark ? const Color(0xFFF3D786) : const Color(0xFF76570D));
    return DecoratedBox(
      decoration: BoxDecoration(
        color: tint.withValues(alpha: dark ? .16 : .10),
        border: Border.all(color: tint.withValues(alpha: .30)),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 10,
          children: [
            Icon(icon, color: ink),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 6,
                children: [
                  Text(
                    title,
                    style: theme.textTheme.titleSmall?.copyWith(color: ink),
                  ),
                  Text(text, style: theme.textTheme.bodySmall),
                  ?action,
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MediaTile extends StatelessWidget {
  const _MediaTile({
    required this.icon,
    required this.label,
    this.subtitle,
    this.image,
    this.onTap,
  });

  final IconData icon;
  final String label;
  final String? subtitle;
  final Uri? image;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(12);
    return Material(
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(color: settingsBorder(context)),
      ),
      color: settingsCanvas(context),
      child: InkWell(
        borderRadius: radius,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 12),
          child: Column(
            spacing: 5,
            children: [
              if (image case final image?)
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: Image.network(
                    image.toString(),
                    height: 36,
                    width: double.infinity,
                    fit: BoxFit.cover,
                    cacheWidth: 192,
                    errorBuilder: (_, _, _) => Icon(icon, size: 20),
                  ),
                )
              else
                Icon(icon, size: 20, color: onTap == null ? null : dgeGold),
              Text(
                label,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.labelSmall,
              ),
              if (subtitle != null)
                Text(
                  subtitle!,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.labelSmall,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
