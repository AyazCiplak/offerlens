package com.offerlens.api.user;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatIllegalArgumentException;

import org.junit.jupiter.api.Test;

class AuthSubjectTests {

  @Test
  void textFormHidesTheValue() {
    assertThat(new AuthSubject("auth0|secret").toString()).doesNotContain("secret");
  }

  @Test
  void rejectsABlankValue() {
    assertThatIllegalArgumentException().isThrownBy(() -> new AuthSubject(" "));
  }
}
