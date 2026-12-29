package com.offerlens.api.database;

import static com.offerlens.api.database.TestDatabase.EMPTY;
import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatCode;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import com.offerlens.api.database.TestDatabase.Role;
import org.flywaydb.core.Flyway;
import org.flywaydb.core.api.exception.FlywayValidateException;
import org.junit.jupiter.api.Test;
import org.springframework.boot.flyway.autoconfigure.FlywayMigrationStrategy;

/** Runs without Spring, on a database no other test uses. */
class MigrationTests {

  private final FlywayMigrationStrategy startupCheck =
      new FlywayConfiguration().validateInsteadOfMigrate();

  // One test, because each step depends on the one before.
  @Test
  void ownerMigratesFromEmptyAndTheAppOnlyValidates() {
    Flyway asApp = TestDatabase.flyway(EMPTY, Role.APP);
    Flyway asOwner = TestDatabase.flyway(EMPTY, Role.OWNER);

    // Before migrating, the startup check fails and doesn't migrate by itself.
    assertThatThrownBy(() -> startupCheck.migrate(asApp))
        .isInstanceOf(FlywayValidateException.class);
    assertThat(asOwner.info().applied()).isEmpty();

    // Even if the app did try to migrate, its role isn't allowed to.
    assertThatThrownBy(asApp::migrate).hasMessageContaining("permission denied");
    assertThat(asOwner.info().applied()).isEmpty();

    asOwner.migrate();

    assertThat(asOwner.info().applied()).isNotEmpty();
    assertThat(asOwner.info().pending()).isEmpty();
    assertThatCode(() -> startupCheck.migrate(asApp)).doesNotThrowAnyException();
  }
}
