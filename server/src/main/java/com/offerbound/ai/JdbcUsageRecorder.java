package com.offerbound.ai;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.jdbc.core.simple.JdbcClient;

/** Writes calls to {@code ai_call}. A failed write is logged and dropped: bookkeeping never fails a user's request. */
class JdbcUsageRecorder implements UsageRecorder {
    private static final Logger log = LoggerFactory.getLogger(JdbcUsageRecorder.class);
    private final JdbcClient jdbc;

    JdbcUsageRecorder(JdbcClient jdbc) {
        this.jdbc = jdbc;
    }

    @Override
    public void record(Call call) {
        try {
            jdbc.sql("""
                    insert into ai_call (prompt_id, prompt_version, tier, model, input_tokens, output_tokens, latency_ms, ok, error)
                    values (?, ?, ?, ?, ?, ?, ?, ?, ?)""")
                    .params(call.promptId(), call.promptVersion(), call.tier().name(), call.model(), call.inputTokens(),
                            call.outputTokens(), call.latencyMs(), call.ok(), truncate(call.error()))
                    .update();
        } catch (RuntimeException e) {
            log.warn("Couldn't record AI call {} on {}: {}", call.promptId(), call.model(), e.getMessage());
        }
    }

    private static String truncate(String error) {
        return error == null || error.length() <= 500 ? error : error.substring(0, 500);
    }
}
