import 'discovered_user.dart';

/// Lifecycle states for username-based user discovery.
enum UserDiscoveryStatus {
  initial,
  loading,
  found,
  notFound,
  error,
}

/// Immutable state managed by [UserDiscoveryController].
final class UserDiscoveryState {
  const UserDiscoveryState({
    this.status = UserDiscoveryStatus.initial,
    this.user,
    this.searchedUsername,
    this.errorMessage,
  });

  final UserDiscoveryStatus status;
  final DiscoveredUser? user;
  final String? searchedUsername;
  final String? errorMessage;

  bool get isLoading => status == UserDiscoveryStatus.loading;
}
