package com.offerlens.api.database;

import static com.offerlens.api.database.TestDatabase.MAIN;
import static org.assertj.core.api.Assertions.assertThat;

import com.offerlens.api.database.TestDatabase.Role;
import java.sql.Connection;
import java.sql.SQLException;
import java.sql.Statement;
import java.util.List;
import java.util.Set;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.jdbc.datasource.SingleConnectionDataSource;

/**
 * Asks the database itself which tables lack protection, so a new table can't be forgotten. It runs
 * as the owner only to create throwaway tables; it reads the catalog, not user data.
 */
class RowLevelSecurityCoverageTests {

  /** Tables without user data. Every other table must have row-level security. */
  private static final Set<String> GLOBAL_TABLES = Set.of("flyway_schema_history");

  private static final String UNPROTECTED_TABLES =
      """
      SELECT c.relname
      FROM pg_class c
      WHERE c.relnamespace = 'public'::regnamespace
        AND c.relkind IN ('r', 'p') -- ordinary and partitioned tables
        AND NOT (
          c.relrowsecurity
          AND c.relforcerowsecurity
          AND EXISTS (SELECT 1 FROM pg_policy p WHERE p.polrelid = c.oid)
        )
      """;

  @Test
  void everyTableWithUserDataHasForcedRowLevelSecurityAndAPolicy() {
    JdbcClient jdbc = JdbcClient.create(TestDatabase.dataSource(MAIN, Role.OWNER));

    assertThat(unprotectedTables(jdbc)).isEmpty();
  }

  /** Proves the check above can fail: each case leaves out one part of the protection. */
  @ParameterizedTest
  @ValueSource(
      strings = {
        "",
        "ALTER TABLE forgotten ENABLE ROW LEVEL SECURITY, FORCE ROW LEVEL SECURITY",
        "ALTER TABLE forgotten ENABLE ROW LEVEL SECURITY; CREATE POLICY p ON forgotten USING (true)",
        "ALTER TABLE forgotten FORCE ROW LEVEL SECURITY; CREATE POLICY p ON forgotten USING (true)"
      })
  void aTableMissingAnyPartIsReported(String incompleteProtection) throws SQLException {
    try (Connection connection = TestDatabase.dataSource(MAIN, Role.OWNER).getConnection();
        Statement statement = connection.createStatement()) {
      connection.setAutoCommit(false); // rolled back below, so other tests never see the table
      statement.execute("CREATE TABLE forgotten (id uuid); " + incompleteProtection);

      JdbcClient jdbc = JdbcClient.create(new SingleConnectionDataSource(connection, true));
      assertThat(unprotectedTables(jdbc)).contains("forgotten");

      connection.rollback();
    }
  }

  private static List<String> unprotectedTables(JdbcClient jdbc) {
    return jdbc.sql(UNPROTECTED_TABLES).query(String.class).list().stream()
        .filter(table -> !GLOBAL_TABLES.contains(table))
        .toList();
  }
}
