package com.offerlens.api.user;

import java.util.Locale;

/** The job levels a user can pick. The database stores them as lower-case text. */
public enum TargetLevel {
  INTERN,
  NEW_GRAD_ENTRY,
  MID,
  SENIOR,
  STAFF_PLUS;

  String code() {
    return name().toLowerCase(Locale.ROOT);
  }

  static TargetLevel fromCode(String code) {
    return valueOf(code.toUpperCase(Locale.ROOT));
  }
}
