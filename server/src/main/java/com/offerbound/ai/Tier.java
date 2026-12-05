package com.offerbound.ai;

/** What a call needs from a model. Configuration maps each tier to an ordered list of models (primary first). */
public enum Tier {
    /** Low first-token latency and cheap: the interviewer's follow-up line. */
    FAST,
    /** Careful reasoning and stable structured output: judging answers and coaching. */
    STRONG
}
