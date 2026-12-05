from app.feedback.evidence import is_quote_of, normalize


def test_normalizing_folds_case_punctuation_and_width():
    assert normalize("  Read-Committed, ＭＶＣＣ!  ") == "read committed mvcc"


def test_a_quote_must_be_in_the_answer_and_long_enough():
    answer = "I'd use MVCC so readers never block writers."
    assert is_quote_of("readers never block writers", answer)
    assert is_quote_of("MVCC, so readers", answer)
    assert not is_quote_of("writers never block readers", answer)
    assert not is_quote_of("I'd", answer)
    assert not is_quote_of(None, answer)
