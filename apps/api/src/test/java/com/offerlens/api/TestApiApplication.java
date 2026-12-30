package com.offerlens.api;

import com.offerlens.api.database.TestDatabase;
import org.springframework.boot.SpringApplication;

/**
 * Runs the API locally with {@code ./gradlew bootTestRun}. It starts a throwaway Postgres in
 * Docker, migrates it, then starts the API against it. The data is gone when the API stops.
 */
class TestApiApplication {

  public static void main(String[] args) {
    SpringApplication.from(ApiApplication::main).with(TestDatabase.class).run(args);
  }
}
