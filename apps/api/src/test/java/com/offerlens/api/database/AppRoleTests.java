package com.offerlens.api.database;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import com.offerlens.api.IntegrationTest;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.jdbc.core.simple.JdbcClient;

/**
 * Checks the application's own connection. If it were the owner or a superuser, Postgres would skip
 * row-level security and the isolation tests would prove nothing.
 */
@IntegrationTest
class AppRoleTests {

  @Autowired private JdbcClient jdbc;

  record ConnectedRole(String name, boolean superuser, boolean bypassesRls) {}

  @Test
  void connectsAsTheRestrictedAppRole() {
    ConnectedRole role =
        jdbc.sql(
                """
                SELECT rolname AS name, rolsuper AS superuser, rolbypassrls AS bypasses_rls
                FROM pg_roles
                WHERE rolname = current_user
                """)
            .query(ConnectedRole.class)
            .single();

    assertThat(role).isEqualTo(new ConnectedRole("offerlens_app", false, false));
  }

  @Test
  void belongsToNoOtherRoleAndOwnsNothing() {
    int memberships =
        jdbc.sql("SELECT count(*) FROM pg_auth_members WHERE member = current_user::regrole")
            .query(Integer.class)
            .single();
    int ownedObjects =
        jdbc.sql(
                """
                SELECT count(*) FROM pg_shdepend
                WHERE refobjid = current_user::regrole AND deptype = 'o'
                """)
            .query(Integer.class)
            .single();

    assertThat(memberships).isZero();
    assertThat(ownedObjects).isZero();
  }

  @ParameterizedTest
  @ValueSource(
      strings = {
        "CREATE TABLE should_fail (id int)",
        "ALTER TABLE users ADD COLUMN should_fail int",
        "ALTER TABLE users DISABLE ROW LEVEL SECURITY",
        "DROP POLICY users_self ON users",
        "UPDATE flyway_schema_history SET checksum = 0",
        "DELETE FROM flyway_schema_history"
      })
  void cannotChangeTheSchemaOrItsHistory(String statement) {
    assertThatThrownBy(() -> jdbc.sql(statement).update())
        .rootCause()
        .message()
        .containsAnyOf("permission denied", "must be owner");
  }
}
