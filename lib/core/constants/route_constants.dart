/// Route paths and names used by GoRouter.
abstract final class RouteConstants {
  static const String splashPath = '/';
  static const String splashName = 'splash';

  static const String loginPath = '/login';
  static const String loginName = 'login';

  static const String otpVerificationPath = '/otp-verification';
  static const String otpVerificationName = 'otpVerification';

  static const String linkPhonePath = '/link-phone';
  static const String linkPhoneName = 'linkPhone';

  static const String profileSetupPath = '/profile-setup';
  static const String profileSetupName = 'profileSetup';

  static const String chatsPath = '/chats';
  static const String chatsName = 'chats';

  static const String peoplePath = '/people';
  static const String peopleName = 'people';

  static const String settingsPath = '/settings';
  static const String settingsName = 'settings';

  static const String privacyPath = '/privacy';
  static const String privacyName = 'privacy';

  static const String profilePath = '/profile';
  static const String profileName = 'profile';

  static const String chatDetailPath = '/chat/:chatId';
  static const String chatDetailName = 'chatDetail';

  static const String discoveredUserProfilePath = '/user-profile';
  static const String discoveredUserProfileName = 'discoveredUserProfile';

  static const String blockedUsersPath = '/blocked-users';
  static const String blockedUsersName = 'blockedUsers';

  static const String createGroupPath = '/create-group';
  static const String createGroupName = 'createGroup';

  static const String groupInfoPath = '/group-info/:chatId';
  static const String groupInfoName = 'groupInfo';
}
