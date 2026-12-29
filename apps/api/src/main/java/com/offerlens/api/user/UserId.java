package com.offerlens.api.user;

import java.util.Objects;
import java.util.UUID;

/** Our own id for a user. A separate type, so another UUID can't be passed by mistake. */
public record UserId(UUID value) {

  public UserId {
    Objects.requireNonNull(value);
  }
}
