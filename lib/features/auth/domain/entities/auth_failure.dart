enum SignInIssue {
  invalidInput('Enter your sign-in details', 'Enter your login and password.'),
  credentials(
    'Email or password doesn’t match',
    'Check your login and password.',
  ),
  restricted(
    'Sign-in needs attention',
    'Check your account email for any instructions before trying again.',
  ),
  throttled(
    'Too many attempts',
    'Wait a little before trying to sign in again.',
  ),
  offline('Connection problem', 'Check your connection and try again.'),
  service(
    'Sign-in is temporarily unavailable',
    'Please try again in a few minutes.',
  );

  SignInIssue(this.title, this.message);

  final String title;
  final String message;
}

class AuthFailure implements Exception {
  const AuthFailure(this.message, {this.signInIssue});

  final String message;
  final SignInIssue? signInIssue;
}
