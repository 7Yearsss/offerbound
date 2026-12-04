package com.offerbound.catalog;

import static org.assertj.core.api.Assertions.assertThat;

import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.web.client.TestRestTemplate;
import org.springframework.boot.testcontainers.service.connection.ServiceConnection;
import org.springframework.http.HttpEntity;
import org.springframework.http.HttpHeaders;
import org.springframework.http.HttpMethod;
import org.springframework.http.HttpStatus;
import org.testcontainers.containers.PostgreSQLContainer;
import org.testcontainers.junit.jupiter.Container;
import org.testcontainers.junit.jupiter.Testcontainers;

/** Full stack against a real Postgres. Skipped where Docker isn't available; always runs in CI. */
@SpringBootTest(webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT)
@Testcontainers(disabledWithoutDocker = true)
class CatalogIntegrationTest {

    @Container
    @ServiceConnection
    static PostgreSQLContainer<?> postgres = new PostgreSQLContainer<>("postgres:16-alpine");

    @Autowired TestRestTemplate http;
    @Autowired CatalogImporter importer;

    @Test
    void importsOnStartupAndServesTheCatalog() throws Exception {
        assertThat(importer.importBundle()).as("second import of the same bundle is a no-op").isFalse();

        var tracks = http.getForEntity("/api/v1/catalog/tracks", String.class);
        assertThat(tracks.getStatusCode()).isEqualTo(HttpStatus.OK);
        assertThat(tracks.getBody()).contains("\"backend\"", "\"behavioral\"");

        var track = http.getForEntity("/api/v1/catalog/tracks/backend", String.class);
        assertThat(track.getBody()).contains("db-transaction-isolation", "db-sharding-partitioning");

        var point = http.getForEntity("/api/v1/catalog/points/db-transaction-isolation", String.class);
        assertThat(point.getStatusCode()).isEqualTo(HttpStatus.OK);
        assertThat(point.getBody()).contains("\"rubric\"", "\"questions\"", "\"referenceAnswer\"");

        assertThat(http.getForEntity("/api/v1/catalog/points/db-sharding-partitioning", String.class).getStatusCode())
                .isEqualTo(HttpStatus.OK);
        assertThat(http.getForEntity("/api/v1/catalog/points/no-such-point", String.class).getStatusCode())
                .isEqualTo(HttpStatus.NOT_FOUND);

        var etag = tracks.getHeaders().getETag();
        var headers = new HttpHeaders();
        headers.setIfNoneMatch(etag);
        var cached = http.exchange("/api/v1/catalog/tracks", HttpMethod.GET, new HttpEntity<>(headers), String.class);
        assertThat(cached.getStatusCode()).isEqualTo(HttpStatus.NOT_MODIFIED);

        assertThat(http.getForEntity("/actuator/health", String.class).getBody()).contains("UP");
    }
}
