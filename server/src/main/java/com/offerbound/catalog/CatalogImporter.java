package com.offerbound.catalog;

import com.fasterxml.jackson.databind.ObjectMapper;
import java.io.IOException;
import java.io.InputStream;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.util.HexFormat;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.boot.context.event.ApplicationReadyEvent;
import org.springframework.context.event.EventListener;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Component;
import org.springframework.transaction.annotation.Transactional;

/**
 * Loads the bundled question bank into Postgres. Idempotent: a bundle whose checksum was already
 * imported is skipped; otherwise everything is upserted and anything no longer in the bundle removed,
 * all in one transaction so readers never see a half-imported catalog.
 */
@Component
class CatalogImporter {
    private static final Logger log = LoggerFactory.getLogger(CatalogImporter.class);

    private final JdbcClient jdbc;
    private final ObjectMapper json;
    private final CatalogProperties properties;

    CatalogImporter(JdbcClient jdbc, ObjectMapper json, CatalogProperties properties) {
        this.jdbc = jdbc;
        this.json = json;
        this.properties = properties;
    }

    @EventListener(ApplicationReadyEvent.class)
    void importOnStartup() throws IOException {
        if (properties.importOnStartup()) importBundle();
    }

    /** Returns true when the catalog changed. */
    @Transactional
    public boolean importBundle() throws IOException {
        byte[] bytes;
        try (InputStream in = properties.source().getInputStream()) {
            bytes = in.readAllBytes();
        }
        String checksum = sha256(bytes);
        boolean seen = jdbc.sql("select exists(select 1 from catalog_import where checksum = ?)")
                .param(checksum).query(Boolean.class).single();
        if (seen) {
            log.info("Catalog {} already imported", checksum.substring(0, 12));
            return false;
        }
        CatalogBundle bundle = json.readValue(bytes, CatalogBundle.class);
        write(bundle);
        jdbc.sql("insert into catalog_import (checksum, bundle_version, point_count) values (?, ?, ?)")
                .params(checksum, bundle.version(), bundle.points().size()).update();
        log.info("Imported catalog {}: {} tracks, {} written points", checksum.substring(0, 12), bundle.tracks().size(), bundle.points().size());
        return true;
    }

    private void write(CatalogBundle bundle) throws IOException {
        Map<String, CatalogBundle.Point> written = new HashMap<>();
        bundle.points().forEach(p -> written.put(p.id(), p));

        for (int t = 0; t < bundle.tracks().size(); t++) {
            var track = bundle.tracks().get(t);
            jdbc.sql("""
                    insert into track (id, title, kind, levels, position) values (?, ?, ?, ?, ?)
                    on conflict (id) do update set title = excluded.title, kind = excluded.kind,
                      levels = excluded.levels, position = excluded.position""")
                    .params(track.id(), track.title(), track.kind(), array(track.levels()), t).update();
            for (int d = 0; d < track.domains().size(); d++) {
                var domain = track.domains().get(d);
                jdbc.sql("""
                        insert into domain (id, track_id, title, position) values (?, ?, ?, ?)
                        on conflict (id) do update set track_id = excluded.track_id, title = excluded.title,
                          position = excluded.position""")
                        .params(domain.id(), track.id(), domain.title(), d).update();
                for (int e = 0; e < domain.points().size(); e++) {
                    var entry = domain.points().get(e);
                    var point = written.get(entry.id());
                    upsertPoint(track.id(), domain.id(), entry, point, e);
                }
            }
        }

        List<String> trackIds = bundle.tracks().stream().map(CatalogBundle.Track::id).toList();
        List<String> domainIds = bundle.tracks().stream().flatMap(t -> t.domains().stream()).map(CatalogBundle.Domain::id).toList();
        List<String> pointIds = bundle.tracks().stream().flatMap(t -> t.domains().stream())
                .flatMap(d -> d.points().stream()).map(CatalogBundle.Entry::id).toList();
        jdbc.sql("delete from knowledge_point where not (id = any(?))").param(array(pointIds)).update();
        jdbc.sql("delete from domain where not (id = any(?))").param(array(domainIds)).update();
        jdbc.sql("delete from track where not (id = any(?))").param(array(trackIds)).update();
    }

    private void upsertPoint(String trackId, String domainId, CatalogBundle.Entry entry, CatalogBundle.Point point, int position) throws IOException {
        jdbc.sql("""
                insert into knowledge_point (id, track_id, domain_id, title, levels, importance, priority, available, position,
                  prerequisites, card, rubric, common_mistakes, follow_ups, questions, updated_at)
                values (:id, :track, :domain, :title, :levels, :importance, :priority, :available, :position,
                  :prerequisites, cast(:card as jsonb), cast(:rubric as jsonb), cast(:mistakes as jsonb),
                  cast(:followUps as jsonb), cast(:questions as jsonb), now())
                on conflict (id) do update set track_id = excluded.track_id, domain_id = excluded.domain_id,
                  title = excluded.title, levels = excluded.levels, importance = excluded.importance,
                  priority = excluded.priority, available = excluded.available, position = excluded.position,
                  prerequisites = excluded.prerequisites, card = excluded.card, rubric = excluded.rubric,
                  common_mistakes = excluded.common_mistakes, follow_ups = excluded.follow_ups,
                  questions = excluded.questions, updated_at = now()""")
                .param("id", entry.id())
                .param("track", trackId)
                .param("domain", domainId)
                .param("title", point != null ? point.title() : titleFromId(entry.id()))
                .param("levels", array(point != null ? point.levels() : List.of()))
                .param("importance", point != null ? point.importance() : 2)
                .param("priority", entry.priority())
                .param("available", entry.available() && point != null)
                .param("position", position)
                .param("prerequisites", array(point != null && point.prerequisites() != null ? point.prerequisites() : List.of()))
                .param("card", point != null ? json.writeValueAsString(point.card()) : null)
                .param("rubric", point != null ? json.writeValueAsString(point.rubric()) : null)
                .param("mistakes", point != null ? json.writeValueAsString(point.commonMistakes()) : null)
                .param("followUps", point != null ? json.writeValueAsString(point.followUps()) : null)
                .param("questions", point != null ? json.writeValueAsString(point.questions()) : null)
                .update();
    }

    /** Planned points have no title yet; "db-sharding-partitioning" becomes "Sharding partitioning". */
    static String titleFromId(String id) {
        String[] parts = id.split("-");
        String rest = String.join(" ", java.util.Arrays.copyOfRange(parts, Math.min(1, parts.length - 1), parts.length));
        return rest.isEmpty() ? id : Character.toUpperCase(rest.charAt(0)) + rest.substring(1);
    }

    private static String[] array(List<String> values) {
        return values == null ? new String[0] : values.toArray(String[]::new);
    }

    static String sha256(byte[] bytes) {
        try {
            return HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(bytes));
        } catch (NoSuchAlgorithmException e) {
            throw new IllegalStateException(e);
        }
    }
}
