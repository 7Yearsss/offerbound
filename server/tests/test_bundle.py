from app.catalog.bundle import Bundle, title_from_id
from app.settings import settings


def test_the_shipped_bundle_parses():
    bundle = Bundle.model_validate_json(settings().catalog_source.read_bytes())
    assert bundle.tracks and bundle.points
    point = bundle.points[0]
    assert point.questions and point.rubric
    written = {p.id for p in bundle.points}
    entries = [e for t in bundle.tracks for d in t.domains for e in d.points]
    assert all(e.id in written for e in entries if e.available)


def test_placeholder_titles_drop_the_domain_prefix():
    assert title_from_id("db-sharding-partitioning") == "Sharding partitioning"
    assert title_from_id("solo") == "Solo"
