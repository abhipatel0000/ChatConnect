import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/constants/app_constants.dart';
import '../../domain/phone_auth_helper.dart';

/// Unified, modern country code picker (default India +91) and mobile number input.
class PhoneNumberInput extends StatelessWidget {
  const PhoneNumberInput({
    super.key,
    required this.selectedCountry,
    required this.onCountryChanged,
    required this.controller,
    this.errorText,
    this.enabled = true,
    this.onChanged,
    this.onSubmitted,
    this.focusNode,
  });

  final CountryCode selectedCountry;
  final ValueChanged<CountryCode> onCountryChanged;
  final TextEditingController controller;
  final String? errorText;
  final bool enabled;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final FocusNode? focusNode;

  Future<void> _showCountryPicker(BuildContext context) async {
    final theme = Theme.of(context);
    final chosen = await showModalBottomSheet<CountryCode>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      builder: (sheetContext) {
        return ListView.separated(
          shrinkWrap: true,
          padding: const EdgeInsets.only(bottom: AppConstants.spaceLg),
          itemCount: PhoneAuthHelper.supportedCountries.length,
          separatorBuilder: (_, _) => const Divider(height: 1),
          itemBuilder: (context, index) {
            final country = PhoneAuthHelper.supportedCountries[index];
            final isSelected = country == selectedCountry;
            return ListTile(
              leading: Text(
                country.flag,
                style: const TextStyle(fontSize: 22),
              ),
              title: Text(country.name),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    country.dialCode,
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: isSelected
                          ? theme.colorScheme.primary
                          : theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  if (isSelected) ...[
                    const SizedBox(width: AppConstants.spaceSm),
                    Icon(
                      Icons.check_circle_rounded,
                      color: theme.colorScheme.primary,
                      size: 18,
                    ),
                  ],
                ],
              ),
              onTap: () => Navigator.of(sheetContext).pop(country),
            );
          },
        );
      },
    );

    if (chosen != null) {
      onCountryChanged(chosen);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hasError = errorText != null && errorText!.isNotEmpty;
    final borderColor = hasError
        ? theme.colorScheme.error
        : theme.colorScheme.outlineVariant.withValues(alpha: 0.9);
    final fillColor =
        theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.42);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          'Mobile Number',
          style: theme.textTheme.labelLarge?.copyWith(
            fontWeight: FontWeight.w600,
            color: theme.colorScheme.onSurface,
          ),
        ),
        const SizedBox(height: AppConstants.spaceSm),
        Container(
          height: 54,
          decoration: BoxDecoration(
            color: fillColor,
            borderRadius: BorderRadius.circular(AppConstants.radiusMd + 2),
            border: Border.all(
              color: borderColor,
              width: hasError ? 1.4 : 1.0,
            ),
          ),
          child: Row(
            children: [
              Semantics(
                button: true,
                label:
                    'Country code ${selectedCountry.name} ${selectedCountry.dialCode}',
                child: InkWell(
                  key: const Key('country_code_selector'),
                  onTap: enabled ? () => _showCountryPicker(context) : null,
                  borderRadius: const BorderRadius.horizontal(
                    left: Radius.circular(AppConstants.radiusMd + 2),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          selectedCountry.flag,
                          style: const TextStyle(fontSize: 20),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          selectedCountry.dialCode,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(width: 2),
                        Icon(
                          Icons.keyboard_arrow_down_rounded,
                          size: 18,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              Container(
                width: 1,
                height: 26,
                color: theme.colorScheme.outlineVariant.withValues(alpha: 0.9),
              ),
              Expanded(
                child: TextFormField(
                  key: const Key('phone_number_field'),
                  controller: controller,
                  focusNode: focusNode,
                  enabled: enabled,
                  keyboardType: TextInputType.phone,
                  textInputAction: TextInputAction.done,
                  autofillHints: const [AutofillHints.telephoneNumberNational],
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[\d\s\-]')),
                    LengthLimitingTextInputFormatter(15),
                  ],
                  style: theme.textTheme.bodyLarge?.copyWith(
                    fontWeight: FontWeight.w500,
                    letterSpacing: 0.6,
                  ),
                  onChanged: onChanged,
                  onFieldSubmitted: onSubmitted,
                  decoration: InputDecoration(
                    hintText: selectedCountry.isoCode == 'IN'
                        ? '98765 43210'
                        : 'Phone number',
                    hintStyle: theme.textTheme.bodyLarge?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant
                          .withValues(alpha: 0.55),
                      letterSpacing: 0.6,
                    ),
                    filled: false,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    errorBorder: InputBorder.none,
                    focusedErrorBorder: InputBorder.none,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 14,
                    ),
                    counterText: '',
                  ),
                ),
              ),
            ],
          ),
        ),
        if (hasError) ...[
          const SizedBox(height: 6),
          Padding(
            padding: const EdgeInsets.only(left: 4),
            child: Row(
              children: [
                Icon(
                  Icons.error_outline_rounded,
                  size: 14,
                  color: theme.colorScheme.error,
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    errorText!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.error,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
