from app.catalog.questions import GradingSpec, RubricItem
from app.voice.budget import (
    STOP_AFTER_SECONDS,
    STOP_AFTER_TURNS,
    WRAP_AFTER_SECONDS,
    WRAP_AFTER_TURNS,
    Budget,
    Pace,
    SpeechGuard,
    instructions,
)


def test_a_question_wraps_up_then_stops_after_enough_turns():
    budget = Budget(started=0.0)
    paces = [budget.heard(f"turn {n}", 1.0) for n in range(1, STOP_AFTER_TURNS + 1)]
    assert paces[: WRAP_AFTER_TURNS - 1] == [Pace.GO] * (WRAP_AFTER_TURNS - 1)
    assert paces[WRAP_AFTER_TURNS - 1] is Pace.WRAP and paces[-1] is Pace.STOP
    assert budget.answer.startswith("turn 1 turn 2")


def test_a_long_question_wraps_up_then_stops_on_time_and_silence_is_not_a_turn():
    budget = Budget(started=0.0)
    assert budget.heard("  ", 1.0) is Pace.GO and budget.turns == []
    assert budget.heard("still going", WRAP_AFTER_SECONDS) is Pace.WRAP
    assert budget.heard("and more", STOP_AFTER_SECONDS) is Pace.STOP


def test_the_instructions_carry_the_question_and_rubric():
    spec = GradingSpec(
        "p", "P", "q1", "How would you rate limit an API?", "", False, (RubricItem("r1", "token bucket", core=True),)
    )
    text = instructions(spec)
    assert "How would you rate limit an API?" in text and "token bucket" in text and "{{" not in text


def test_the_guard_drops_praise_and_holds_a_closing_question_until_the_turn_ends():
    guard = SpeechGuard()
    assert guard.feed("That's an impressive result. Batching the ") == []
    assert guard.feed("writes, okay. What did you ") == ["Batching the writes, okay."]
    assert guard.feed("measure?") == []
    assert guard.end(finishing=False) == ["What did you measure?"]


def test_a_question_said_as_the_model_ends_the_question_is_dropped():
    guard = SpeechGuard()
    assert guard.feed("Got it. How does that shape your next role? ") == ["Got it."]
    assert guard.end(finishing=True) == []


def test_a_question_followed_by_more_speech_is_released_in_order():
    guard = SpeechGuard()
    assert guard.feed("Can you assume one region? Take your time. ") == [
        "Can you assume one region?",
        "Take your time.",
    ]


def test_the_guard_drops_stage_directions():
    guard = SpeechGuard()
    assert guard.feed("How would you keep it atomic? (Waiting for candidate) ") == []
    assert guard.end(finishing=False) == ["How would you keep it atomic?"]
