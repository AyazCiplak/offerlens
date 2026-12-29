package com.offerlens.api.user;

import java.util.function.Supplier;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Component;
import org.springframework.transaction.PlatformTransactionManager;
import org.springframework.transaction.support.TransactionSynchronizationManager;
import org.springframework.transaction.support.TransactionTemplate;

/**
 * Opens a transaction, tells Postgres who it is for, then runs the work. The row-level security
 * policies read the setting. Use it through {@link UserTransaction} or {@link SignInTransaction}.
 */
@Component
class TransactionWithSetting {

  private final TransactionTemplate transaction;
  private final JdbcClient jdbc;

  TransactionWithSetting(PlatformTransactionManager transactionManager, JdbcClient jdbc) {
    this.transaction = new TransactionTemplate(transactionManager);
    this.jdbc = jdbc;
  }

  <T> T run(String setting, String value, Supplier<T> work) {
    // Joining a transaction that is already open would change who it is for halfway through.
    if (TransactionSynchronizationManager.isActualTransactionActive()) {
      throw new IllegalStateException("A transaction is already open");
    }
    return transaction.execute(status -> {
      // true = only for this transaction. Postgres clears it on commit or rollback, so the
      // next request that reuses this connection doesn't inherit it.
      jdbc.sql("SELECT set_config(:setting, :value, true)")
          .param("setting", setting)
          .param("value", value)
          .query(String.class)
          .single();
      return work.get();
    });
  }
}
