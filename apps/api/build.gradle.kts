plugins {
    java
    id("org.springframework.boot") version "4.2.0"
    id("io.spring.dependency-management") version "1.1.7"
    id("com.diffplug.spotless") version "8.12.0"
}

group = "com.offerlens"
version = "0.0.1-SNAPSHOT"
description = "Offerlens API"

java {
    toolchain {
        // Compile and test with JDK 25, whatever the shell's default Java is.
        languageVersion = JavaLanguageVersion.of(25)
    }
}

repositories {
    mavenCentral()
}

dependencies {
    implementation("org.springframework.boot:spring-boot-starter-webmvc")
    testImplementation("org.springframework.boot:spring-boot-starter-webmvc-test")
    testRuntimeOnly("org.junit.platform:junit-platform-launcher")
}

tasks.withType<Test> {
    useJUnitPlatform()
}

// Format check: `spotlessCheck` runs as part of `check`; `spotlessApply` fixes formatting.
spotless {
    java {
        // Pinned so a Spotless upgrade never changes the formatting on its own.
        googleJavaFormat("2.0.0")
    }
}
