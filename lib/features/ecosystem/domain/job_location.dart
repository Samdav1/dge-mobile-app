import 'dart:convert';

typedef JobLocation = ({String country, String state, String city});

final _metadata = RegExp('<!--job_location:(.*?)-->');
final _locationLine = RegExp(r'^📍 Location: *([^\r\n]+)', multiLine: true);

String jobDescription(String value) =>
    value.replaceAll(_metadata, '').replaceAll(_locationLine, '').trim();

String jobLocationLabel(String value) {
  final metadata = _metadata.firstMatch(value)?.group(1);
  if (metadata != null) {
    try {
      final location = jsonDecode(metadata);
      if (location is Map<String, dynamic>) {
        final label = ['city', 'state', 'country']
            .map((key) => location[key])
            .whereType<String>()
            .where((part) => part.trim().isNotEmpty)
            .join(', ');
        if (label.isNotEmpty) return label;
      }
    } on FormatException {
      // Older jobs may only contain a readable location line.
    }
  }
  return _locationLine.firstMatch(value)?.group(1)?.trim() ?? '';
}

String descriptionWithJobLocation(String description, JobLocation location) {
  final parts = {
    'country': location.country,
    'state': location.state,
    if (location.city.isNotEmpty) 'city': location.city,
  };
  final label = parts.values.toList().reversed.join(', ');
  // Keep the format used by the website and the existing backend filters.
  final metadata = jsonEncode(parts).replaceAll('>', r'\u003e');
  return '${jobDescription(description)}\n\n'
      '📍 Location: $label\n<!--job_location:$metadata-->';
}
