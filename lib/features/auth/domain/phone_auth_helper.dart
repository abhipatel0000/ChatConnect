import '../../../core/utils/app_result.dart';

/// Supported country dial code option for phone number authentication.
final class CountryCode {
  const CountryCode({
    required this.name,
    required this.isoCode,
    required this.dialCode,
    required this.flag,
    this.exactLength,
  });

  final String name;
  final String isoCode;
  final String dialCode;
  final String flag;
  final int? exactLength;

  String get displayLabel => '$flag  $dialCode';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is CountryCode &&
          other.isoCode == isoCode &&
          other.dialCode == dialCode);

  @override
  int get hashCode => Object.hash(isoCode, dialCode);
}

/// Utilities for validating, formatting (E.164), and masking phone numbers.
abstract final class PhoneAuthHelper {
  static const CountryCode defaultCountry = CountryCode(
    name: 'India',
    isoCode: 'IN',
    dialCode: '+91',
    flag: '🇮🇳',
    exactLength: 10,
  );

  static const List<CountryCode> supportedCountries = [
    defaultCountry,
    CountryCode(name: 'United States', isoCode: 'US', dialCode: '+1', flag: '🇺🇸', exactLength: 10),
    CountryCode(name: 'United Kingdom', isoCode: 'GB', dialCode: '+44', flag: '🇬🇧'),
    CountryCode(name: 'Canada', isoCode: 'CA', dialCode: '+1', flag: '🇨🇦', exactLength: 10),
    CountryCode(name: 'Australia', isoCode: 'AU', dialCode: '+61', flag: '🇦🇺'),
    CountryCode(name: 'United Arab Emirates', isoCode: 'AE', dialCode: '+971', flag: '🇦🇪'),
    CountryCode(name: 'Singapore', isoCode: 'SG', dialCode: '+65', flag: '🇸🇬', exactLength: 8),
    CountryCode(name: 'Germany', isoCode: 'DE', dialCode: '+49', flag: '🇩🇪'),
    CountryCode(name: 'France', isoCode: 'FR', dialCode: '+33', flag: '🇫🇷'),
    CountryCode(name: 'Japan', isoCode: 'JP', dialCode: '+81', flag: '🇯🇵'),
  ];

  /// Validates [rawNumber] for [country] and returns E.164 format (e.g. `+919876543210`).
  static AppResult<String> validateAndFormat({
    required CountryCode country,
    required String rawNumber,
  }) {
    final trimmed = rawNumber.trim();
    if (trimmed.isEmpty) {
      return const AppError(
        AppFailure(message: 'Please enter your mobile number.'),
      );
    }

    final digits = trimmed.replaceAll(RegExp(r'\D'), '');
    if (digits.isEmpty) {
      return const AppError(
        AppFailure(message: 'Please enter a valid mobile number using digits only.'),
      );
    }

    if (country.exactLength != null) {
      if (digits.length != country.exactLength) {
        return AppError(
          AppFailure(
            message:
                'Please enter a valid ${country.exactLength}-digit mobile number for ${country.name}.',
          ),
        );
      }
    } else if (digits.length < 7 || digits.length > 15) {
      return const AppError(
        AppFailure(message: 'Please enter a valid mobile number (7 to 15 digits).'),
      );
    }

    final e164 = '${country.dialCode}$digits';
    final totalDigits = e164.replaceAll('+', '').length;
    if (totalDigits < 8 || totalDigits > 15) {
      return const AppError(
        AppFailure(message: 'Please enter a valid international phone number.'),
      );
    }

    return AppSuccess(e164);
  }

  /// Formats an E.164 phone number into a masked display string, e.g. `+91 •••••• 3210`.
  static String maskPhoneNumber(String e164) {
    final cleaned = e164.trim();
    if (cleaned.isEmpty) return '';

    final country = _matchCountry(cleaned);
    final digitsOnly = cleaned.replaceAll(RegExp(r'\D'), '');

    if (country != null) {
      final dialDigits = country.dialCode.replaceAll('+', '');
      final localDigits = digitsOnly.length > dialDigits.length
          ? digitsOnly.substring(dialDigits.length)
          : digitsOnly;
      if (localDigits.length <= 4) {
        return '${country.dialCode} $localDigits';
      }
      final visible = localDigits.substring(localDigits.length - 4);
      final masked = '•' * (localDigits.length - 4);
      return '${country.dialCode} $masked $visible';
    }

    if (digitsOnly.length <= 4) return cleaned;
    final visible = digitsOnly.substring(digitsOnly.length - 4);
    final masked = '•' * (digitsOnly.length - 4);
    final prefix = cleaned.startsWith('+') ? '+' : '';
    return '$prefix$masked $visible';
  }

  static CountryCode? _matchCountry(String e164) {
    final sorted = [...supportedCountries]
      ..sort((a, b) => b.dialCode.length.compareTo(a.dialCode.length));
    for (final country in sorted) {
      if (e164.startsWith(country.dialCode)) {
        return country;
      }
    }
    return null;
  }
}
