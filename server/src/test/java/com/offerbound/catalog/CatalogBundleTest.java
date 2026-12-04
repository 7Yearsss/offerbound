package com.offerbound.catalog;

import static org.assertj.core.api.Assertions.assertThat;

import com.fasterxml.jackson.databind.ObjectMapper;
import java.io.InputStream;
import java.util.HashSet;
import java.util.Set;
import org.junit.jupiter.api.Test;

/** Parses the real bundle without a database, so it runs anywhere. */
class CatalogBundleTest {

    private CatalogBundle load() throws Exception {
        try (InputStream in = getClass().getResourceAsStream("/catalog/content.json")) {
            assertThat(in).as("content.json copied in by the build").isNotNull();
            return new ObjectMapper().readValue(in, CatalogBundle.class);
        }
    }

    @Test
    void bundleParsesAndPointsBelongToListedDomains() throws Exception {
        var bundle = load();
        assertThat(bundle.tracks()).extracting(CatalogBundle.Track::id).contains("backend", "ai-engineer", "behavioral");
        Set<String> domains = new HashSet<>();
        bundle.tracks().forEach(t -> t.domains().forEach(d -> domains.add(d.id())));
        assertThat(bundle.points()).isNotEmpty().allSatisfy(p -> {
            assertThat(domains).contains(p.domain());
            assertThat(p.questions().size()).isPositive();
            assertThat(p.rubric().size()).isGreaterThanOrEqualTo(3);
        });
    }

    @Test
    void plannedPointsGetReadableTitles() {
        assertThat(CatalogImporter.titleFromId("db-sharding-partitioning")).isEqualTo("Sharding partitioning");
        assertThat(CatalogImporter.titleFromId("solo")).isEqualTo("Solo");
    }

    @Test
    void checksumIsStable() {
        assertThat(CatalogImporter.sha256("a".getBytes())).isEqualTo(CatalogImporter.sha256("a".getBytes())).hasSize(64);
    }
}
