package com.offerbound.ai;

import java.time.Duration;
import java.util.List;
import java.util.Map;
import org.springframework.boot.context.properties.ConfigurationProperties;

/**
 * Gateway and tier configuration ({@code offerbound.ai.*}). With no base URL or key, AI is off and every feature
 * keeps its offline result.
 *
 * @param baseUrl        the gateway's base URL, e.g. {@code https://gateway.example.com}; {@code /v1/chat/completions} is appended
 * @param apiKey         the gateway key
 * @param models         per tier, the models to try in order: the first is the primary, the rest are fallbacks
 * @param connectTimeout how long to wait for a connection
 * @param requestTimeout how long one model may take before the next one is tried
 */
@ConfigurationProperties("offerbound.ai")
public record AiProperties(String baseUrl, String apiKey, Map<Tier, List<String>> models,
                           Duration connectTimeout, Duration requestTimeout) {
    public AiProperties {
        // Env vars give comma-separated lists; an unset one binds as an empty or blank entry, which means "none".
        var cleaned = new java.util.EnumMap<Tier, List<String>>(Tier.class);
        if (models != null) {
            models.forEach((tier, names) -> {
                List<String> kept = names == null ? List.of() : names.stream().map(String::strip).filter(n -> !n.isEmpty()).toList();
                if (!kept.isEmpty()) cleaned.put(tier, kept);
            });
        }
        models = Map.copyOf(cleaned);
        if (connectTimeout == null) connectTimeout = Duration.ofSeconds(3);
        if (requestTimeout == null) requestTimeout = Duration.ofSeconds(30);
    }

    public boolean configured() {
        return baseUrl != null && !baseUrl.isBlank() && apiKey != null && !apiKey.isBlank() && !models.isEmpty();
    }

    public List<String> modelsFor(Tier tier) {
        return models.getOrDefault(tier, List.of());
    }
}
