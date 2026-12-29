package com.offerlens.api.user;

import java.util.function.Supplier;
import org.springframework.stereotype.Component;

/**
 * Like {@link UserTransaction}, but for sign-in, when we know the Auth0 subject and not yet our own
 * user id. Package-private on purpose: only sign-in may identify a user this way.
 */
@Component
class SignInTransaction {

  private final TransactionWithSetting transaction;

  SignInTransaction(TransactionWithSetting transaction) {
    this.transaction = transaction;
  }

  <T> T run(AuthSubject subject, Supplier<T> work) {
    return transaction.run("app.auth_subject", subject.value(), work);
  }
}
