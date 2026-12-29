package com.offerlens.api.user;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import com.offerlens.api.IntegrationTest;
import java.util.List;
import java.util.UUID;
import java.util.function.Supplier;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.EnumSource;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.jdbc.core.simple.JdbcClient;

/**
 * The queries here leave out {@code WHERE user_id = …} on purpose, so only the transaction helpers
 * and row-level security decide what is visible.
 */
@IntegrationTest
class TransactionIsolationTests {

  @Autowired private JdbcClient jdbc;
  @Autowired private UserTransaction userTransaction;
  @Autowired private SignInTransaction signInTransaction;

  private AuthSubject subjectA;
  private UserId userA;
  private UserId userB;

  @BeforeEach
  void createTwoUsers() {
    subjectA = newSubject();
    userA = createUser(subjectA);
    userB = createUser(newSubject());
  }

  @Test
  void eachUserSeesOnlyTheirOwnRow() {
    assertThat(userTransaction.run(userA, this::visibleUsers)).containsExactly(userA);
    assertThat(userTransaction.run(userB, this::visibleUsers)).containsExactly(userB);
    assertThat(signInTransaction.run(subjectA, this::visibleUsers)).containsExactly(userA);
  }

  @Test
  void updatesReachOnlyTheUsersOwnRow() {
    int updated =
        userTransaction.run(
            userB, () -> jdbc.sql("UPDATE users SET email = 'b@example.com'").update());

    assertThat(updated).isEqualTo(1);
    assertThat(userTransaction.run(userA, this::visibleEmails)).containsOnlyNulls();
  }

  @Test
  void outsideAHelperNothingIsVisibleAndNothingCanBeWritten() {
    assertThat(visibleUsers()).isEmpty();
    assertThat(jdbc.sql("UPDATE users SET email = 'x@example.com'").update()).isZero();
    assertThatThrownBy(() -> insertUser(newSubject()))
        .rootCause()
        .hasMessageContaining("violates row-level security policy");
  }

  enum Helper {
    USER,
    SIGN_IN
  }

  @ParameterizedTest
  @EnumSource
  void aReusedConnectionForgetsTheUserAfterCommit(Helper helper) {
    int connection =
        run(
            helper,
            () -> {
              assertThat(visibleUsers()).containsExactly(userA);
              return connectionId();
            });

    assertThatConnectionHasNoUser(connection);
  }

  @ParameterizedTest
  @EnumSource
  void aReusedConnectionForgetsTheUserAfterRollback(Helper helper) {
    int[] connection = new int[1];

    assertThatThrownBy(() ->
            run(
                helper,
                () -> {
                  jdbc.sql("UPDATE users SET email = 'undone@example.com'").update();
                  connection[0] = connectionId();
                  throw new IllegalArgumentException("work failed");
                }))
        .isInstanceOf(IllegalArgumentException.class);

    assertThatConnectionHasNoUser(connection[0]);
    assertThat(userTransaction.run(userA, this::visibleEmails)).containsOnlyNulls();
  }

  @Test
  void aHelperRefusesToRunInsideAnotherTransaction() {
    assertThatThrownBy(
            () -> userTransaction.run(userA, () -> userTransaction.run(userB, this::visibleUsers)))
        .isInstanceOf(IllegalStateException.class);
    assertThatThrownBy(() ->
            signInTransaction.run(subjectA, () -> userTransaction.run(userB, this::visibleUsers)))
        .isInstanceOf(IllegalStateException.class);
  }

  private void assertThatConnectionHasNoUser(int previousConnection) {
    // Without this, a new connection would pass the test without proving anything.
    assertThat(connectionId()).as("same pooled connection").isEqualTo(previousConnection);
    assertThat(visibleUsers()).isEmpty();
  }

  private <T> T run(Helper helper, Supplier<T> work) {
    return switch (helper) {
      case USER -> userTransaction.run(userA, work);
      case SIGN_IN -> signInTransaction.run(subjectA, work);
    };
  }

  private List<UserId> visibleUsers() {
    return jdbc.sql("SELECT id FROM users").query(UUID.class).list().stream()
        .map(UserId::new)
        .toList();
  }

  private List<String> visibleEmails() {
    return jdbc.sql("SELECT email FROM users").query(String.class).list();
  }

  /** The Postgres process serving this connection, which identifies it. */
  private int connectionId() {
    return jdbc.sql("SELECT pg_backend_pid()").query(Integer.class).single();
  }

  private UserId createUser(AuthSubject subject) {
    return signInTransaction.run(subject, () -> insertUser(subject));
  }

  private UserId insertUser(AuthSubject subject) {
    return new UserId(
        jdbc.sql("INSERT INTO users (auth_subject) VALUES (:subject) RETURNING id")
            .param("subject", subject.value())
            .query(UUID.class)
            .single());
  }

  private static AuthSubject newSubject() {
    return new AuthSubject("test|" + UUID.randomUUID());
  }
}
