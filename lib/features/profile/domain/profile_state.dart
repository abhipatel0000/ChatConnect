import 'user_model.dart';

/// Lifecycle states for the authenticated user's Firestore profile.
enum ProfileStatus {
  initial,
  loading,
  needsSetup,
  ready,
  saving,
  error,
}

/// Immutable state managed by [ProfileController].
final class ProfileState {
  const ProfileState({
    this.status = ProfileStatus.initial,
    this.profile,
    this.errorMessage,
  });

  final ProfileStatus status;
  final UserModel? profile;
  final String? errorMessage;

  bool get isBusy =>
      status == ProfileStatus.loading || status == ProfileStatus.saving;

  ProfileState copyWith({
    ProfileStatus? status,
    UserModel? profile,
    bool clearProfile = false,
    String? errorMessage,
    bool clearError = false,
  }) {
    return ProfileState(
      status: status ?? this.status,
      profile: clearProfile ? null : (profile ?? this.profile),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}
