package com.offerbound.ai;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import com.fasterxml.jackson.databind.ObjectMapper;
import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import jakarta.validation.constraints.NotBlank;
import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.Deque;
import java.util.List;
import java.util.function.Consumer;
import org.junit.jupiter.api.Test;

class StructuredOutputTest {
    record Grade(@NotBlank String id, @Min(0) @Max(2) int score, String evidence) {}

    /** Answers with the queued texts in order and remembers every request it saw. */
    static final class ScriptedModel implements ChatModel {
        final Deque<String> replies = new ArrayDeque<>();
        final List<ChatRequest> seen = new ArrayList<>();

        ScriptedModel(String... replies) {
            this.replies.addAll(List.of(replies));
        }

        @Override
        public Completion complete(ChatRequest request) {
            seen.add(request);
            return new Completion(replies.removeFirst(), "fake", 10, 5, 1);
        }

        @Override
        public Completion stream(ChatRequest request, Consumer<String> onDelta) {
            throw new UnsupportedOperationException();
        }

        @Override
        public boolean available() {
            return true;
        }
    }

    private static ChatModel.ChatRequest request() {
        return new ChatModel.ChatRequest(Tier.STRONG, "judge", "v1", List.of(ChatModel.Message.user("Grade it.")), 0, 300, null);
    }

    @Test
    void parsesAValidResultFirstTime() {
        var model = new ScriptedModel("{\"id\":\"r1\",\"score\":2,\"evidence\":\"cache the response\",\"extra\":true}");

        var result = new StructuredOutput(model, new ObjectMapper()).call(request(), Grade.class);

        assertThat(result.value()).isEqualTo(new Grade("r1", 2, "cache the response"));
        assertThat(result.attempts()).isEqualTo(1);
    }

    @Test
    void acceptsJsonWrappedInACodeFence() {
        var model = new ScriptedModel("```json\n{\"id\":\"r1\",\"score\":1,\"evidence\":null}\n```");

        var result = new StructuredOutput(model, new ObjectMapper()).call(request(), Grade.class);

        assertThat(result.value().score()).isEqualTo(1);
    }

    @Test
    void retriesOnceAndTellsTheModelWhatWasWrong() {
        var model = new ScriptedModel("{\"id\":\"r1\",\"score\":7}", "{\"id\":\"r1\",\"score\":2}");

        var result = new StructuredOutput(model, new ObjectMapper()).call(request(), Grade.class);

        assertThat(result.attempts()).isEqualTo(2);
        var retry = model.seen.get(1).messages();
        assertThat(retry).hasSize(3);
        assertThat(retry.get(1).role()).isEqualTo(ChatModel.Role.ASSISTANT);
        assertThat(retry.get(2).content()).contains("score must be less than or equal to 2");
    }

    @Test
    void runsTheCallersOwnCheck() {
        var model = new ScriptedModel("{\"id\":\"r1\",\"score\":2,\"evidence\":\"made up\"}", "{\"id\":\"r1\",\"score\":0,\"evidence\":null}");
        String answer = "we store the response under the key";

        var result = new StructuredOutput(model, new ObjectMapper()).call(request(), Grade.class,
                grade -> grade.evidence() == null || answer.contains(grade.evidence())
                        ? List.of()
                        : List.of("evidence \"" + grade.evidence() + "\" is not a quote from the answer"));

        assertThat(result.value().score()).isZero();
        assertThat(model.seen.get(1).messages().getLast().content()).contains("is not a quote from the answer");
    }

    @Test
    void givesUpAfterTwoBadResults() {
        var model = new ScriptedModel("not json", "{\"score\":1}");

        assertThatThrownBy(() -> new StructuredOutput(model, new ObjectMapper()).call(request(), Grade.class))
                .isInstanceOfSatisfying(AiException.class, e -> assertThat(e.kind()).isEqualTo(AiException.Kind.INVALID_OUTPUT))
                .hasMessageContaining("id must not be blank");
    }
}
