package com.offerlens.api.user;

/** The Auth0 {@code sub} from a validated token. It identifies a person, so never log it. */
public record AuthSubject(String value) {

  public AuthSubject {
    if (value == null || value.isBlank()) {
      throw new IllegalArgumentException("The auth subject must not be blank");
    }
  }

  /** Leaves out the value, so logging this object by accident doesn't reveal it. */
  @Override
  public String toString() {
    return "AuthSubject[hidden]";
  }
}
