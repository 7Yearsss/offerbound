package com.offerbound;

import org.springframework.boot.SpringApplication;
import org.springframework.boot.autoconfigure.SpringBootApplication;
import org.springframework.boot.context.properties.ConfigurationPropertiesScan;

/**
 * Modular monolith: each top-level package (catalog, identity, interview, …) is a Spring Modulith module
 * and talks to the others only through its public API or events (docs/03-architecture.md §3).
 */
@SpringBootApplication
@ConfigurationPropertiesScan
public class OfferboundApplication {
    public static void main(String[] args) {
        SpringApplication.run(OfferboundApplication.class, args);
    }
}
