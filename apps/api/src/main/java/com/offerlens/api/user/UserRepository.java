package com.offerlens.api.user;

import java.sql.Array;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.time.OffsetDateTime;
import java.util.List;
import java.util.Optional;
import java.util.UUID;
import java.util.stream.Collectors;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Repository;

/**
 * SQL for the users table. Call it inside a {@link UserTransaction} or, for the methods that take
 * an {@link AuthSubject}, a {@link SignInTransaction}. Outside one, it finds and changes nothing.
 */
@Repository
class UserRepository {

  private final JdbcClient jdbc;

  UserRepository(JdbcClient jdbc) {
    this.jdbc = jdbc;
  }

  // --- Sign-in: the only methods not scoped by UserId, because it isn't known yet ---

  Optional<UserId> findId(AuthSubject subject) {
    return jdbc.sql("SELECT id FROM users WHERE auth_subject = :subject")
        .param("subject", subject.value())
        .query(UUID.class)
        .optional()
        .map(UserId::new);
  }

  /** Returns empty if the user already exists, for example because of a simultaneous sign-in. */
  Optional<UserId> createIfAbsent(AuthSubject subject, String email, String displayName) {
    return jdbc.sql(
            """
            INSERT INTO users (auth_subject, email, display_name)
            VALUES (:subject, :email, :displayName)
            ON CONFLICT (auth_subject) DO NOTHING
            RETURNING id
            """)
        .param("subject", subject.value())
        .param("email", email)
        .param("displayName", displayName)
        .query(UUID.class)
        .optional()
        .map(UserId::new);
  }

  /** Returns whether anything changed. An unchanged email isn't written. */
  boolean refreshEmail(AuthSubject subject, String email) {
    int updated =
        jdbc.sql(
                """
                UPDATE users
                SET email = :email
                WHERE auth_subject = :subject
                  AND email IS DISTINCT FROM :email
                """)
            .param("subject", subject.value())
            .param("email", email)
            .update();
    return updated > 0;
  }

  // --- Signed in ---

  Optional<User> find(UserId userId) {
    return jdbc.sql(
            """
            SELECT id, email, display_name, onboarding_completed_at,
                   target_levels, preferred_locations
            FROM users
            WHERE id = :userId
            """)
        .param("userId", userId.value())
        .query(UserRepository::toUser)
        .optional();
  }

  /** Returns whether anything changed. Unchanged preferences aren't written. */
  boolean updatePreferences(UserId userId, Preferences preferences) {
    int updated =
        jdbc.sql(
                """
                UPDATE users
                SET target_levels = :targetLevels,
                    preferred_locations = :preferredLocations
                WHERE id = :userId
                  -- The driver sends varchar[], which Postgres won't compare with text[].
                  AND (target_levels IS DISTINCT FROM CAST(:targetLevels AS text[])
                       OR preferred_locations IS DISTINCT FROM CAST(:preferredLocations AS text[]))
                """)
            .param("userId", userId.value())
            // Sorted, because a set has no fixed order and arrays compare in order.
            .param(
                "targetLevels",
                preferences.targetLevels().stream()
                    .sorted()
                    .map(TargetLevel::code)
                    .toArray(String[]::new))
            .param("preferredLocations", preferences.preferredLocations().toArray(String[]::new))
            .update();
    return updated > 0;
  }

  /** Returns whether anything changed. The first completion time is kept. */
  boolean completeOnboarding(UserId userId) {
    int updated =
        jdbc.sql(
                """
                UPDATE users
                SET onboarding_completed_at = now()
                WHERE id = :userId
                  AND onboarding_completed_at IS NULL
                """)
            .param("userId", userId.value())
            .update();
    return updated > 0;
  }

  private static User toUser(ResultSet row, int rowNumber) throws SQLException {
    OffsetDateTime onboardingCompletedAt =
        row.getObject("onboarding_completed_at", OffsetDateTime.class);
    return new User(
        new UserId(row.getObject("id", UUID.class)),
        row.getString("email"),
        row.getString("display_name"),
        onboardingCompletedAt == null ? null : onboardingCompletedAt.toInstant(),
        new Preferences(
            textArray(row, "target_levels").stream()
                .map(TargetLevel::fromCode)
                .collect(Collectors.toSet()),
            textArray(row, "preferred_locations")));
  }

  private static List<String> textArray(ResultSet row, String column) throws SQLException {
    Array array = row.getArray(column);
    return array == null ? List.of() : List.of((String[]) array.getArray());
  }
}
