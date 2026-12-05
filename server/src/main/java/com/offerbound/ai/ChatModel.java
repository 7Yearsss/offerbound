package com.offerbound.ai;

import com.fasterxml.jackson.databind.JsonNode;
import java.util.List;
import java.util.Objects;
import java.util.function.Consumer;

/** A language model behind the gateway. Implementations fail over between the tier's models on their own. */
public interface ChatModel {

    /** Whole response at once. Throws {@link AiException} when every model of the tier failed or AI is disabled. */
    Completion complete(ChatRequest request);

    /** Streams text deltas to {@code onDelta} as they arrive, then returns the whole completion. */
    Completion stream(ChatRequest request, Consumer<String> onDelta);

    /** False when no gateway is configured; features then keep their offline results. */
    boolean available();

    enum Role { SYSTEM, USER, ASSISTANT }

    record Message(Role role, String content) {
        public Message {
            Objects.requireNonNull(role);
            Objects.requireNonNull(content);
        }

        public static Message system(String content) { return new Message(Role.SYSTEM, content); }

        public static Message user(String content) { return new Message(Role.USER, content); }

        public static Message assistant(String content) { return new Message(Role.ASSISTANT, content); }
    }

    /**
     * One call. {@code promptId} and {@code promptVersion} are recorded with the call so quality and cost can be
     * compared per prompt version. {@code jsonSchema}, when set, asks the gateway for output matching it.
     */
    record ChatRequest(Tier tier, String promptId, String promptVersion, List<Message> messages,
                       double temperature, int maxTokens, JsonNode jsonSchema) {
        public ChatRequest {
            Objects.requireNonNull(tier);
            Objects.requireNonNull(promptId);
            messages = List.copyOf(messages);
            if (messages.isEmpty()) throw new IllegalArgumentException("a request needs at least one message");
            if (maxTokens <= 0) throw new IllegalArgumentException("maxTokens must be positive");
        }

        public ChatRequest withMessages(List<Message> replacement) {
            return new ChatRequest(tier, promptId, promptVersion, replacement, temperature, maxTokens, jsonSchema);
        }
    }

    record Completion(String text, String model, int inputTokens, int outputTokens, long latencyMs) {}
}
