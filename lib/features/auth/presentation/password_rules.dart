final passwordRules = <(String, bool Function(String))>[
  ('At least 8 characters', (value) => value.runes.length >= 8),
  ('An uppercase letter (A–Z)', RegExp('[A-Z]').hasMatch),
  ('A lowercase letter (a–z)', RegExp('[a-z]').hasMatch),
  ('A number (0–9)', RegExp('[0-9]').hasMatch),
  ('A special character', RegExp(r'[^A-Za-z0-9\s]').hasMatch),
];
