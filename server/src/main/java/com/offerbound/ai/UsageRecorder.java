package com.offerbound.ai;

/** Where every model call is written down: which prompt version, which model, how many tokens, how long, whether it worked. */
public interface UsageRecorder {
    record Call(String promptId, String promptVersion, Tier tier, String model, int inputTokens, int outputTokens,
                long latencyMs, boolean ok, String error) {}

    void record(Call call);
}
