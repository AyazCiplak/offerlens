package com.offerlens.api.user;

import static com.offerlens.api.user.TargetLevel.MID;
import static com.offerlens.api.user.TargetLevel.SENIOR;
import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import com.offerlens.api.IntegrationTest;
import java.time.OffsetDateTime;
import java.util.List;
import java.util.Set;
import java.util.UUID;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.jdbc.core.simple.JdbcClient;

@IntegrationTest
class UserRepositoryTests {

  private static final Preferences PREFERENCES =
      new Preferences(Set.of(SENIOR, MID), List.of("Toronto", "Remote"));

  @Autowired private UserRepository users;
  @Autowired private UserTransaction userTransaction;
  @Autowired private SignIn signIn;
  @Autowired private JdbcClient jdbc;

  private AuthSubject subjectA;
  private UserId userA;
  private UserId userB;

  @BeforeEach
  void createTwoUsers() {
    subjectA = new AuthSubject("test|" + UUID.randomUUID());
    userA = signIn.signIn(subjectA, "ada@example.com", "Ada Example");
    userB = signIn.signIn(new AuthSubject("test|" + UUID.randomUUID()), "bob@example.com", "Bob");
  }

  @Test
  void findsANewUser() {
    assertThat(find(userA))
        .isEqualTo(
            new User(
                userA,
                "ada@example.com",
                "Ada Example",
                null,
                new Preferences(Set.of(), List.of())));
  }

  @Test
  void updatesPreferences() {
    assertThat(userTransaction.run(userA, () -> users.updatePreferences(userA, PREFERENCES)))
        .isTrue();

    assertThat(find(userA).preferences()).isEqualTo(PREFERENCES);
  }

  @Test
  void unchangedPreferencesAreNotWritten() {
    userTransaction.run(userA, () -> users.updatePreferences(userA, PREFERENCES));
    OffsetDateTime before = updatedAt(userA);

    Preferences same = new Preferences(Set.of(MID, SENIOR), List.of("Toronto", "Remote"));
    assertThat(userTransaction.run(userA, () -> users.updatePreferences(userA, same))).isFalse();

    assertThat(updatedAt(userA)).isEqualTo(before);
  }

  @Test
  void completesOnboardingOnce() {
    assertThat(userTransaction.run(userA, () -> users.completeOnboarding(userA))).isTrue();
    User completed = find(userA);
    assertThat(completed.onboardingCompletedAt()).isNotNull();

    assertThat(userTransaction.run(userA, () -> users.completeOnboarding(userA))).isFalse();
    assertThat(find(userA)).isEqualTo(completed);
  }

  /**
   * User B is signed in but asks for A. This fails if either protection is missing: without
   * row-level security B would reach A's row, and without the query's own filter B's row.
   */
  @Test
  void userBCannotReadOrChangeUserA() {
    User before = find(userA);

    assertThat(userTransaction.run(userB, () -> users.find(userA))).isEmpty();
    assertThat(userTransaction.run(userB, () -> users.findId(subjectA))).isEmpty();
    assertThat(userTransaction.run(userB, () -> users.updatePreferences(userA, PREFERENCES)))
        .isFalse();
    assertThat(userTransaction.run(userB, () -> users.completeOnboarding(userA))).isFalse();
    assertThat(userTransaction.run(userB, () -> users.refreshEmail(subjectA, "x@example.com")))
        .isFalse();

    assertThat(find(userA)).isEqualTo(before);
  }

  @Test
  void userBCannotInsertARowAsUserA() {
    assertThatThrownBy(
            () -> userTransaction.run(userB, () -> users.createIfAbsent(subjectA, null, null)))
        .rootCause()
        .hasMessageContaining("violates row-level security policy");
  }

  @Test
  void outsideATransactionHelperNothingIsFoundOrChanged() {
    assertThat(users.find(userA)).isEmpty();
    assertThat(users.findId(subjectA)).isEmpty();
    assertThat(users.updatePreferences(userA, PREFERENCES)).isFalse();
  }

  @Test
  void textFormHidesPersonalData() {
    assertThat(find(userA).toString()).doesNotContain("ada@example.com", "Ada Example");
  }

  private User find(UserId userId) {
    return userTransaction.run(userId, () -> users.find(userId)).orElseThrow();
  }

  private OffsetDateTime updatedAt(UserId userId) {
    return userTransaction.run(
        userId,
        () -> jdbc.sql("SELECT updated_at FROM users").query(OffsetDateTime.class).single());
  }
}
