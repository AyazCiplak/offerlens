package com.offerlens.api.user;

import static java.util.concurrent.TimeUnit.SECONDS;
import static org.assertj.core.api.Assertions.assertThat;

import com.offerlens.api.IntegrationTest;
import java.time.Duration;
import java.time.Instant;
import java.time.OffsetDateTime;
import java.util.UUID;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CountDownLatch;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.jdbc.core.simple.JdbcClient;

@IntegrationTest
class SignInTests {

  @Autowired private SignIn signIn;
  @Autowired private SignInTransaction signInTransaction;
  @Autowired private UserTransaction userTransaction;
  @Autowired private UserRepository users;
  @Autowired private JdbcClient jdbc;

  private AuthSubject subject;

  @BeforeEach
  void newSubject() {
    subject = new AuthSubject("test|" + UUID.randomUUID());
  }

  @Test
  void firstSignInCreatesTheUserFromTheSubjectAlone() {
    UserId id = signIn.signIn(subject, null, null);

    assertThat(find(id).id()).isEqualTo(id);
  }

  @Test
  void signingInAgainReturnsTheSameUserAndWritesNothing() {
    UserId first = signIn.signIn(subject, "ada@example.com", "Ada Example");
    OffsetDateTime updatedAt = updatedAt(first);

    UserId second = signIn.signIn(subject, "ada@example.com", "Ada Example");

    assertThat(second).isEqualTo(first);
    assertThat(updatedAt(first)).isEqualTo(updatedAt);
  }

  @Test
  void aChangedEmailIsStoredButTheDisplayNameIsKept() {
    UserId id = signIn.signIn(subject, "old@example.com", "Ada Example");

    signIn.signIn(subject, "new@example.com", "Another Name");

    assertThat(find(id).email()).isEqualTo("new@example.com");
    assertThat(find(id).displayName()).isEqualTo("Ada Example");
  }

  @Test
  void aMissingEmailKeepsTheStoredOne() {
    UserId id = signIn.signIn(subject, "ada@example.com", null);

    signIn.signIn(subject, null, null);

    assertThat(find(id).email()).isEqualTo("ada@example.com");
  }

  /**
   * Forces the overlap instead of hoping for it: the first sign-in inserts the user and holds its
   * transaction open until Postgres reports that the second one is waiting for it.
   */
  @Test
  void twoFirstSignInsAtTheSameTimeGiveOneUser() throws Exception {
    CompletableFuture<Integer> firstInserted = new CompletableFuture<>();
    CountDownLatch letFirstCommit = new CountDownLatch(1);

    CompletableFuture<UserId> first =
        CompletableFuture.supplyAsync(() ->
            signInTransaction.run(
                subject,
                () -> {
                  UserId id = users.createIfAbsent(subject, null, null).orElseThrow();
                  firstInserted.complete(connectionId());
                  await(letFirstCommit);
                  return id;
                }));
    int firstConnection = firstInserted.get(10, SECONDS);

    CompletableFuture<UserId> second =
        CompletableFuture.supplyAsync(() -> signIn.signIn(subject, null, null));
    try {
      waitUntilSomethingIsBlockedBy(firstConnection);
    } finally {
      letFirstCommit.countDown();
    }

    assertThat(second.get(10, SECONDS)).isEqualTo(first.get(10, SECONDS));
  }

  private void waitUntilSomethingIsBlockedBy(int connection) throws InterruptedException {
    Instant deadline = Instant.now().plus(Duration.ofSeconds(10));
    while (!isBlocking(connection)) {
      assertThat(Instant.now()).as("second sign-in never waited").isBefore(deadline);
      Thread.sleep(20);
    }
  }

  private boolean isBlocking(int connection) {
    return jdbc.sql(
            """
            SELECT EXISTS (
              SELECT 1 FROM pg_stat_activity WHERE :connection = ANY (pg_blocking_pids(pid))
            )
            """)
        .param("connection", connection)
        .query(Boolean.class)
        .single();
  }

  private int connectionId() {
    return jdbc.sql("SELECT pg_backend_pid()").query(Integer.class).single();
  }

  private static void await(CountDownLatch latch) {
    try {
      assertThat(latch.await(20, SECONDS)).isTrue();
    } catch (InterruptedException e) {
      throw new IllegalStateException(e);
    }
  }

  private User find(UserId id) {
    return userTransaction.run(id, () -> users.find(id)).orElseThrow();
  }

  private OffsetDateTime updatedAt(UserId id) {
    return userTransaction.run(
        id, () -> jdbc.sql("SELECT updated_at FROM users").query(OffsetDateTime.class).single());
  }
}
