package com.offerlens.api.database;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.assertj.core.util.Throwables.getStackTrace;

import com.offerlens.api.IntegrationTest;
import java.time.OffsetDateTime;
import java.util.List;
import java.util.UUID;
import java.util.function.Supplier;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.transaction.support.TransactionTemplate;

/** What the database itself guarantees about users, whatever the application code does. */
@IntegrationTest
class UsersTableTests {

  @Autowired private JdbcClient jdbc;
  @Autowired private JdbcTemplate jdbcTemplate;
  @Autowired private TransactionTemplate transaction;

  private String subject;
  private UUID userId;

  @BeforeEach
  void createUser() {
    subject = "test|" + UUID.randomUUID();
    userId =
        asUser(() ->
            jdbc.sql("INSERT INTO users (auth_subject) VALUES (:subject) RETURNING id")
                .param("subject", subject)
                .query(UUID.class)
                .single());
  }

  @Test
  void idIsAUuidVersion7() {
    assertThat(userId.version()).isEqualTo(7);
  }

  @Test
  void updatedAtMovesOnUpdateAndCreatedAtDoesNot() {
    Timestamps before = timestamps();

    asUser(() ->
        jdbc.sql("UPDATE users SET email = 'ada@example.com' WHERE id = :id")
            .param("id", userId)
            .update());

    Timestamps after = timestamps();
    assertThat(after.updatedAt()).isAfter(before.updatedAt());
    assertThat(after.createdAt()).isEqualTo(before.createdAt());
  }

  @ParameterizedTest
  @ValueSource(
      strings = {
        "DELETE FROM users WHERE id = :id",
        "UPDATE users SET id = uuidv7() WHERE id = :id",
        "UPDATE users SET auth_subject = 'someone-else' WHERE id = :id",
        "UPDATE users SET display_name = 'New Name' WHERE id = :id"
      })
  void appCannotDeleteUsersOrChangeTheirIdentity(String statement) {
    assertThatThrownBy(() -> asUser(() -> jdbc.sql(statement).param("id", userId).update()))
        .rootCause()
        .hasMessageContaining("permission denied for table users");
  }

  /**
   * For a failed batch, the driver would normally put the SQL and its values in the error message.
   * (For single statements, Postgres already hides them on tables with row-level security.)
   */
  @Test
  void failedBatchDoesNotRevealValuesInErrors() {
    List<Object[]> duplicate = List.<Object[]>of(new Object[] {subject});

    assertThatThrownBy(() ->
            asUser(() ->
                jdbcTemplate.batchUpdate("INSERT INTO users (auth_subject) VALUES (?)", duplicate)))
        .hasStackTraceContaining("users_auth_subject_key")
        .satisfies(error -> assertThat(getStackTrace(error)).doesNotContain(subject));
  }

  record Timestamps(OffsetDateTime createdAt, OffsetDateTime updatedAt) {}

  private Timestamps timestamps() {
    return asUser(() ->
        jdbc.sql("SELECT created_at, updated_at FROM users WHERE id = :id")
            .param("id", userId)
            .query(Timestamps.class)
            .single());
  }

  /** Each call is its own transaction, allowed to see only this test's user. */
  private <T> T asUser(Supplier<T> work) {
    return transaction.execute(status -> {
      jdbc.sql("SELECT set_config('app.auth_subject', :subject, true)")
          .param("subject", subject)
          .query(String.class)
          .single();
      return work.get();
    });
  }
}
