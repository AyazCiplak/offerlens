package com.offerlens.api.user;

import java.util.List;
import java.util.Set;

/** What a user is looking for. Empty means not set. */
public record Preferences(Set<TargetLevel> targetLevels, List<String> preferredLocations) {

  public Preferences {
    targetLevels = Set.copyOf(targetLevels);
    preferredLocations = List.copyOf(preferredLocations);
  }
}
