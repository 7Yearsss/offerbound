# Offerbound server

Spring Boot 3.4 · Java 21 · Spring Modulith · PostgreSQL + Flyway.

```
docker compose -f server/docker-compose.yml up -d
cd server && mvn spring-boot:run
```

- `GET /api/v1/catalog/tracks`: every track, with written and planned point counts
- `GET /api/v1/catalog/tracks/{id}`: domains and points of one track
- `GET /api/v1/catalog/points/{id}`: one point with its full content (404 while it is only planned)
- `GET /actuator/health`

The question bank is the same `content.json` the app ships. The build copies it in, and startup imports it, skipping the import when its checksum is unchanged. Catalog responses carry ETags.

Tests: `mvn verify`. The Postgres tests need Docker and are skipped without it; CI always runs them.

Image, built from the repository root: `docker build -f server/Dockerfile .`
