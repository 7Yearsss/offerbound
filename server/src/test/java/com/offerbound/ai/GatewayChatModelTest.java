package com.offerbound.ai;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.sun.net.httpserver.HttpExchange;
import com.sun.net.httpserver.HttpServer;
import java.io.IOException;
import java.net.InetSocketAddress;
import java.nio.charset.StandardCharsets;
import java.time.Duration;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.concurrent.CopyOnWriteArrayList;
import java.util.concurrent.Executors;
import java.util.function.BiConsumer;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;

/** Runs the client against a fake OpenAI-compatible gateway on localhost. */
class GatewayChatModelTest {
    private final ObjectMapper json = new ObjectMapper();
    private final List<JsonNode> requests = new CopyOnWriteArrayList<>();
    private final List<UsageRecorder.Call> calls = new CopyOnWriteArrayList<>();
    private HttpServer server;
    private volatile BiConsumer<JsonNode, HttpExchange> handler;

    @BeforeEach
    void start() throws IOException {
        server = HttpServer.create(new InetSocketAddress("127.0.0.1", 0), 0);
        server.createContext("/v1/chat/completions", exchange -> {
            JsonNode body = json.readTree(exchange.getRequestBody());
            requests.add(body);
            assertThat(exchange.getRequestHeaders().getFirst("Authorization")).isEqualTo("Bearer test-key");
            handler.accept(body, exchange);
        });
        server.setExecutor(Executors.newCachedThreadPool());
        server.start();
    }

    @AfterEach
    void stop() {
        server.stop(0);
    }

    private GatewayChatModel model(Duration timeout) {
        var properties = new AiProperties("http://127.0.0.1:" + server.getAddress().getPort(), "test-key",
                Map.of(Tier.STRONG, List.of("primary", "backup")), Duration.ofSeconds(2), timeout);
        return new GatewayChatModel(properties, json, calls::add);
    }

    private static ChatModel.ChatRequest request() {
        return new ChatModel.ChatRequest(Tier.STRONG, "judge", "abcd1234",
                List.of(ChatModel.Message.system("You grade answers."), ChatModel.Message.user("Grade this.")), 0, 400, null);
    }

    private static void reply(HttpExchange exchange, int status, String body) {
        try {
            byte[] bytes = body.getBytes(StandardCharsets.UTF_8);
            exchange.sendResponseHeaders(status, bytes.length);
            exchange.getResponseBody().write(bytes);
            exchange.close();
        } catch (IOException e) {
            throw new RuntimeException(e);
        }
    }

    private static String completion(String model, String text) {
        return """
                {"model":"%s","choices":[{"message":{"role":"assistant","content":%s}}],
                 "usage":{"prompt_tokens":120,"completion_tokens":30}}""".formatted(model, quote(text));
    }

    private static String quote(String text) {
        return "\"" + text.replace("\\", "\\\\").replace("\"", "\\\"") + "\"";
    }

    @Test
    void sendsTheRequestAndReadsTheCompletion() {
        handler = (body, exchange) -> reply(exchange, 200, completion("primary-2026", "Looks good."));

        var result = model(Duration.ofSeconds(5)).complete(request());

        assertThat(result.text()).isEqualTo("Looks good.");
        assertThat(result.model()).isEqualTo("primary-2026");
        assertThat(result.inputTokens()).isEqualTo(120);
        assertThat(result.outputTokens()).isEqualTo(30);
        JsonNode sent = requests.getFirst();
        assertThat(sent.path("model").asText()).isEqualTo("primary");
        assertThat(sent.path("max_tokens").asInt()).isEqualTo(400);
        assertThat(sent.path("messages").get(0).path("role").asText()).isEqualTo("system");
        assertThat(sent.path("messages").get(1).path("content").asText()).isEqualTo("Grade this.");
        assertThat(sent.has("response_format")).isFalse();
        assertThat(calls).singleElement().satisfies(call -> {
            assertThat(call.ok()).isTrue();
            assertThat(call.promptId()).isEqualTo("judge");
            assertThat(call.promptVersion()).isEqualTo("abcd1234");
            assertThat(call.model()).isEqualTo("primary-2026");
        });
    }

    @Test
    void asksForTheSchemaWhenOneIsGiven() throws IOException {
        handler = (body, exchange) -> reply(exchange, 200, completion("primary", "{}"));
        JsonNode schema = json.readTree("{\"type\":\"object\",\"properties\":{}}");
        var withSchema = new ChatModel.ChatRequest(Tier.STRONG, "feedback/judge", "v", request().messages(), 0, 400, schema);

        model(Duration.ofSeconds(5)).complete(withSchema);

        JsonNode format = requests.getFirst().path("response_format");
        assertThat(format.path("type").asText()).isEqualTo("json_schema");
        assertThat(format.path("json_schema").path("name").asText()).isEqualTo("feedback_judge");
        assertThat(format.path("json_schema").path("schema")).isEqualTo(schema);
    }

    @Test
    void failsOverToTheNextModelOnAServerError() {
        handler = (body, exchange) -> {
            if (body.path("model").asText().equals("primary")) reply(exchange, 503, "overloaded");
            else reply(exchange, 200, completion("backup", "From the backup."));
        };

        var result = model(Duration.ofSeconds(5)).complete(request());

        assertThat(result.text()).isEqualTo("From the backup.");
        assertThat(requests).extracting(r -> r.path("model").asText()).containsExactly("primary", "backup");
        assertThat(calls).extracting(UsageRecorder.Call::ok).containsExactly(false, true);
    }

    @Test
    void failsOverWhenAModelIsTooSlow() {
        handler = (body, exchange) -> {
            if (body.path("model").asText().equals("primary")) {
                try {
                    Thread.sleep(1500);
                } catch (InterruptedException ignored) {
                    Thread.currentThread().interrupt();
                }
            }
            reply(exchange, 200, completion(body.path("model").asText(), "ok"));
        };

        var result = model(Duration.ofMillis(500)).complete(request());

        assertThat(result.model()).isEqualTo("backup");
        assertThat(calls.getFirst().error()).contains("timed out");
    }

    @Test
    void stopsOnABadRequestInsteadOfTryingAnotherModel() {
        handler = (body, exchange) -> reply(exchange, 400, "{\"error\":\"bad schema\"}");

        assertThatThrownBy(() -> model(Duration.ofSeconds(5)).complete(request()))
                .isInstanceOfSatisfying(AiException.class, e -> assertThat(e.kind()).isEqualTo(AiException.Kind.UNAVAILABLE))
                .hasMessageContaining("HTTP 400");
        assertThat(requests).hasSize(1);
    }

    @Test
    void reportsUnavailableWhenEveryModelFails() {
        handler = (body, exchange) -> reply(exchange, 500, "down");

        assertThatThrownBy(() -> model(Duration.ofSeconds(5)).complete(request()))
                .isInstanceOfSatisfying(AiException.class, e -> assertThat(e.kind()).isEqualTo(AiException.Kind.UNAVAILABLE));
        assertThat(requests).hasSize(2);
    }

    @Test
    void streamsDeltasAndReadsUsageFromTheLastChunk() {
        handler = (body, exchange) -> {
            assertThat(body.path("stream").asBoolean()).isTrue();
            assertThat(body.path("stream_options").path("include_usage").asBoolean()).isTrue();
            reply(exchange, 200, """
                    data: {"model":"primary-2026","choices":[{"delta":{"role":"assistant"}}]}

                    data: {"model":"primary-2026","choices":[{"delta":{"content":"Good "}}]}

                    data: {"model":"primary-2026","choices":[{"delta":{"content":"answer."}}]}

                    data: {"model":"primary-2026","choices":[],"usage":{"prompt_tokens":80,"completion_tokens":4}}

                    data: [DONE]

                    """);
        };
        var deltas = new ArrayList<String>();

        var result = model(Duration.ofSeconds(5)).stream(request(), deltas::add);

        assertThat(deltas).containsExactly("Good ", "answer.");
        assertThat(result.text()).isEqualTo("Good answer.");
        assertThat(result.inputTokens()).isEqualTo(80);
        assertThat(result.outputTokens()).isEqualTo(4);
    }

    @Test
    void isOffWithoutAGateway() {
        var off = new GatewayChatModel(new AiProperties("", "", Map.of(), null, null), json, calls::add);

        assertThat(off.available()).isFalse();
        assertThatThrownBy(() -> off.complete(request()))
                .isInstanceOfSatisfying(AiException.class, e -> assertThat(e.kind()).isEqualTo(AiException.Kind.DISABLED));
    }

    @Test
    void ignoresBlankModelNamesFromUnsetEnvironmentVariables() {
        var properties = new AiProperties("http://gateway", "key", Map.of(Tier.FAST, List.of(" "), Tier.STRONG, List.of("a", "")), null, null);

        assertThat(properties.modelsFor(Tier.FAST)).isEmpty();
        assertThat(properties.modelsFor(Tier.STRONG)).containsExactly("a");
        assertThat(properties.configured()).isTrue();
        assertThat(new AiProperties("http://gateway", "key", Map.of(Tier.FAST, List.of("")), null, null).configured()).isFalse();
    }
}
