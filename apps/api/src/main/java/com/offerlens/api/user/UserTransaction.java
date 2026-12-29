package com.offerlens.api.user;

import java.util.function.Supplier;
import org.springframework.stereotype.Component;

/**
 * Runs database work for one signed-in user, in one transaction. Postgres shows and changes only
 * that user's rows. Outside it, private tables look empty.
 */
@Component
public class UserTransaction {

  private final TransactionWithSetting transaction;

  UserTransaction(TransactionWithSetting transaction) {
    this.transaction = transaction;
  }

  public <T> T run(UserId userId, Supplier<T> work) {
    return transaction.run("app.user_id", userId.value().toString(), work);
  }
}
