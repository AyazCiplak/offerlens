package com.offerlens.api.user;

import org.springframework.stereotype.Service;

/** Turns a validated Auth0 identity into our own user, creating it on the first sign-in. */
@Service
public class SignIn {

  private final SignInTransaction transaction;
  private final UserRepository users;

  SignIn(SignInTransaction transaction, UserRepository users) {
    this.transaction = transaction;
    this.users = users;
  }

  /**
   * @param email may be null; an existing email is then kept
   * @param displayName may be null; only used when the user is created
   */
  public UserId signIn(AuthSubject subject, String email, String displayName) {
    return transaction.run(
        subject,
        () -> {
          UserId id = findOrCreate(subject, email, displayName);
          if (email != null) {
            users.refreshEmail(subject, email);
          }
          return id;
        });
  }

  private UserId findOrCreate(AuthSubject subject, String email, String displayName) {
    return users
        .findId(subject)
        .or(() -> users.createIfAbsent(subject, email, displayName))
        // Another sign-in created the user between the two statements above.
        .or(() -> users.findId(subject))
        .orElseThrow();
  }
}
