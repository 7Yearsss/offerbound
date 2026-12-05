package com.offerbound.ai;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import java.util.Map;
import org.junit.jupiter.api.Test;
import org.springframework.core.io.DefaultResourceLoader;

class PromptRegistryTest {
    private final PromptRegistry registry = new PromptRegistry(new DefaultResourceLoader());

    @Test
    void loadsAPromptAndFillsItsPlaceholders() {
        var prompt = registry.get("test-greeting");

        assertThat(prompt.render(Map.of("name", "Sam", "topic", "caching $1"))).isEqualTo("Say hello to Sam about caching $1.\n");
        assertThat(prompt.version()).hasSize(8).isEqualTo(PromptRegistry.version(prompt.template()));
    }

    @Test
    void failsLoudlyOnAMissingValue() {
        assertThatThrownBy(() -> registry.get("test-greeting").render(Map.of("name", "Sam")))
                .hasMessageContaining("needs a value for topic");
    }

    @Test
    void rejectsUnknownOrUnsafeIds() {
        assertThatThrownBy(() -> registry.get("nope")).hasMessageContaining("No prompt nope");
        assertThatThrownBy(() -> registry.get("../application")).hasMessageContaining("Bad prompt id");
    }

    @Test
    void versionChangesWithTheText() {
        assertThat(PromptRegistry.version("a")).isNotEqualTo(PromptRegistry.version("b"));
    }
}
