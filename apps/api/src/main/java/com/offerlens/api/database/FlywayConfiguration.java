package com.offerlens.api.database;

import org.flywaydb.core.Flyway;
import org.springframework.boot.flyway.autoconfigure.FlywayMigrationStrategy;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;

@Configuration
class FlywayConfiguration {

  /**
   * Replaces Spring Boot's default of migrating at startup. The pipeline migrates as {@code
   * offerlens_owner}; the API only checks that the database has run every migration it was built
   * with, and refuses to start if not.
   */
  @Bean
  FlywayMigrationStrategy validateInsteadOfMigrate() {
    return Flyway::validate;
  }
}
