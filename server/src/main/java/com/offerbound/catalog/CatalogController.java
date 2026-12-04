package com.offerbound.catalog;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import org.springframework.http.ResponseEntity;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

/** Read-only catalog API. Responses carry ETags (see CatalogWebConfig) so the app can poll cheaply. */
@RestController
@RequestMapping("/api/v1/catalog")
class CatalogController {
    private final JdbcClient jdbc;
    private final ObjectMapper json;

    CatalogController(JdbcClient jdbc, ObjectMapper json) {
        this.jdbc = jdbc;
        this.json = json;
    }

    record TrackSummary(String id, String title, String kind, int written, int planned) {}

    record PointEntry(String id, String title, String priority, boolean available) {}

    record DomainView(String id, String title, List<PointEntry> points) {}

    record TrackView(String id, String title, String kind, List<String> levels, List<DomainView> domains) {}

    @GetMapping("/tracks")
    List<TrackSummary> tracks() {
        return jdbc.sql("""
                select t.id, t.title, t.kind,
                  count(p.id) filter (where p.available) as written, count(p.id) as planned
                from track t left join knowledge_point p on p.track_id = t.id
                group by t.id order by t.position""")
                .query((rs, i) -> new TrackSummary(rs.getString("id"), rs.getString("title"), rs.getString("kind"),
                        rs.getInt("written"), rs.getInt("planned")))
                .list();
    }

    @GetMapping("/tracks/{id}")
    ResponseEntity<TrackView> track(@PathVariable String id) {
        var track = jdbc.sql("select id, title, kind, levels from track where id = ?").param(id)
                .query((rs, i) -> new Object[] {rs.getString("id"), rs.getString("title"), rs.getString("kind"),
                        List.of((String[]) rs.getArray("levels").getArray())})
                .optional();
        if (track.isEmpty()) return ResponseEntity.notFound().build();

        Map<String, DomainView> domains = new LinkedHashMap<>();
        jdbc.sql("select id, title from domain where track_id = ? order by position").param(id)
                .query((rs, i) -> new DomainView(rs.getString("id"), rs.getString("title"), new ArrayList<>()))
                .list().forEach(d -> domains.put(d.id(), d));
        jdbc.sql("select id, title, priority, available, domain_id from knowledge_point where track_id = ? order by position")
                .param(id)
                .query((rs, i) -> Map.entry(rs.getString("domain_id"),
                        new PointEntry(rs.getString("id"), rs.getString("title"), rs.getString("priority"), rs.getBoolean("available"))))
                .list()
                .forEach(e -> {
                    var domain = domains.get(e.getKey());
                    if (domain != null) domain.points().add(e.getValue());
                });
        Object[] t = track.get();
        @SuppressWarnings("unchecked")
        List<String> levels = (List<String>) t[3];
        return ResponseEntity.ok(new TrackView((String) t[0], (String) t[1], (String) t[2], levels, List.copyOf(domains.values())));
    }

    @GetMapping("/points/{id}")
    ResponseEntity<JsonNode> point(@PathVariable String id) {
        return jdbc.sql("""
                select id, track_id, domain_id, title, levels, importance, prerequisites,
                  card, rubric, common_mistakes, follow_ups, questions
                from knowledge_point where id = ? and available""")
                .param(id)
                .query((rs, i) -> {
                    var node = json.createObjectNode();
                    node.put("id", rs.getString("id"));
                    node.put("track", rs.getString("track_id"));
                    node.put("domain", rs.getString("domain_id"));
                    node.put("title", rs.getString("title"));
                    node.set("levels", json.valueToTree(rs.getArray("levels").getArray()));
                    node.put("importance", rs.getInt("importance"));
                    node.set("prerequisites", json.valueToTree(rs.getArray("prerequisites").getArray()));
                    for (String column : List.of("card", "rubric", "common_mistakes", "follow_ups", "questions")) {
                        try {
                            String key = column.equals("common_mistakes") ? "commonMistakes" : column.equals("follow_ups") ? "followUps" : column;
                            node.set(key, json.readTree(rs.getString(column)));
                        } catch (Exception e) {
                            throw new IllegalStateException("Bad JSON in " + column + " for " + id, e);
                        }
                    }
                    return (JsonNode) node;
                })
                .optional()
                .map(ResponseEntity::ok)
                .orElseGet(() -> ResponseEntity.notFound().build());
    }
}
