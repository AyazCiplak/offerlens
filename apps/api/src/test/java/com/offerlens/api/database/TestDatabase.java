package com.offerlens.api.database;

import org.flywaydb.core.Flyway;
import org.springframework.boot.jdbc.autoconfigure.JdbcConnectionDetails;
import org.springframework.boot.test.context.TestConfiguration;
import org.springframework.context.annotation.Bean;
import org.springframework.jdbc.datasource.DriverManagerDataSource;
import org.testcontainers.postgresql.PostgreSQLContainer;
import org.testcontainers.utility.MountableFile;

/**
 * One Postgres container, shared by every test class and removed when the test run ends. The roles
 * mirror Neon: migrations run as the owner, and the application connects as the restricted app
 * role. Nothing uses the container's superuser after the roles are created.
 */
@TestConfiguration(proxyBeanMethods = false)
public class TestDatabase {

  /** Same major version as Neon. Dependabot can't see this tag, so update it by hand. */
  private static final String IMAGE = "postgres:18.7-alpine";

  static final String MAIN = "offerlens";
  static final String EMPTY = "offerlens_empty";

  enum Role {
    OWNER("offerlens_owner", "owner-test-password"),
    APP("offerlens_app", "app-test-password");

    final String username;
    final String password;

    Role(String username, String password) {
      this.username = username;
      this.password = password;
    }
  }

  private static final PostgreSQLContainer CONTAINER =
      new PostgreSQLContainer(IMAGE)
          .withCopyFileToContainer(
              MountableFile.forClasspathResource("database/create-roles.sql"),
              "/docker-entrypoint-initdb.d/create-roles.sql");

  static {
    CONTAINER.start();
    flyway(MAIN, Role.OWNER).migrate();
  }

  static Flyway flyway(String database, Role role) {
    return Flyway.configure().dataSource(url(database), role.username, role.password).load();
  }

  /** Opens a new connection each time, outside the application's pool. */
  static DriverManagerDataSource dataSource(String database, Role role) {
    return new DriverManagerDataSource(url(database), role.username, role.password);
  }

  private static String url(String database) {
    return "jdbc:postgresql://%s:%d/%s"
        .formatted(
            CONTAINER.getHost(),
            CONTAINER.getMappedPort(PostgreSQLContainer.POSTGRESQL_PORT),
            database);
  }

  /** Gives the application its connection, as the app role. */
  @Bean
  JdbcConnectionDetails jdbcConnectionDetails() {
    return new JdbcConnectionDetails() {
      @Override
      public String getJdbcUrl() {
        return url(MAIN);
      }

      @Override
      public String getUsername() {
        return Role.APP.username;
      }

      @Override
      public String getPassword() {
        return Role.APP.password;
      }
    };
  }
}
