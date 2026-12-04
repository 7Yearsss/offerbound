package com.offerbound.catalog;

import com.fasterxml.jackson.annotation.JsonIgnoreProperties;
import com.fasterxml.jackson.databind.JsonNode;
import java.util.List;

/** The question bank as built by tools/content (the same file the app ships with). */
@JsonIgnoreProperties(ignoreUnknown = true)
public record CatalogBundle(int version, List<Track> tracks, List<Point> points) {

    @JsonIgnoreProperties(ignoreUnknown = true)
    public record Track(String id, String title, String kind, List<String> levels, List<Domain> domains) {}

    @JsonIgnoreProperties(ignoreUnknown = true)
    public record Domain(String id, String title, List<Entry> points) {}

    @JsonIgnoreProperties(ignoreUnknown = true)
    public record Entry(String id, String priority, boolean available) {}

    /** A written knowledge point; nested parts stay as JSON because they're always read whole. */
    @JsonIgnoreProperties(ignoreUnknown = true)
    public record Point(
            String id,
            String track,
            String title,
            String domain,
            List<String> levels,
            int importance,
            List<String> prerequisites,
            JsonNode card,
            JsonNode rubric,
            JsonNode commonMistakes,
            JsonNode followUps,
            JsonNode questions) {}
}
