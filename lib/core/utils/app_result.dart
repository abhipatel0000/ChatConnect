/// Represents a failure returned from a repository or service layer.
final class AppFailure {
  const AppFailure({
    required this.message,
    this.code,
    this.cause,
  });

  final String message;
  final String? code;
  final Object? cause;

  @override
  String toString() => 'AppFailure(code: $code, message: $message)';
}

/// Discriminated result type for repository and service operations.
sealed class AppResult<T> {
  const AppResult();
}

final class AppSuccess<T> extends AppResult<T> {
  const AppSuccess(this.data);
  final T data;
}

final class AppError<T> extends AppResult<T> {
  const AppError(this.failure);
  final AppFailure failure;
}
