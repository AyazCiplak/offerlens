package com.offerlens.api.user;

import java.time.Instant;

/**
 * A user as stored in our database.
 *
 * @param email may be null
 * @param displayName may be null
 * @param onboardingCompletedAt null means onboarding should still be shown
 */
public record User(
    UserId id,
    String email,
    String displayName,
    Instant onboardingCompletedAt,
    Preferences preferences) {

  /** Shows only the id, so logging this object by accident doesn't reveal personal data. */
  @Override
  public String toString() {
    return "User[id=" + id.value() + "]";
  }
}
