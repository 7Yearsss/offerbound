package com.offerbound.ai;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.databind.node.ArrayNode;
import com.fasterxml.jackson.databind.node.ObjectNode;
import java.io.BufferedReader;
import java.io.IOException;
import java.io.InputStream;
import java.io.InputStreamReader;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.net.http.HttpTimeoutException;
import java.nio.charset.StandardCharsets;
import java.util.List;
import java.util.Locale;
import java.util.function.Consumer;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;

/**
 * Calls an OpenAI-compatible gateway (new-api) at {@code POST {baseUrl}/v1/chat/completions}.
 *
 * <p>Each tier has an ordered list of models. A model that times out, is rate limited or answers with a server error
 * is skipped and the next one tried, so a vendor outage is invisible to users. Other client errors (a bad request)
 * stop at once, since another model would fail the same way. A stream that already sent text to the caller is never
 * retried on another model, so a user never sees an answer restart halfway.
 */
class GatewayChatModel implements ChatModel {
    private static final Logger log = LoggerFactory.getLogger(GatewayChatModel.class);

    private final AiProperties properties;
    private final HttpClient http;
    private final ObjectMapper json;
    private final UsageRecorder usage;

    GatewayChatModel(AiProperties properties, ObjectMapper json, UsageRecorder usage) {
        this.properties = properties;
        this.json = json;
        this.usage = usage;
        this.http = HttpClient.newBuilder()
                .connectTimeout(properties.connectTimeout())
                .version(HttpClient.Version.HTTP_1_1)
                .build();
    }

    @Override
    public boolean available() {
        return properties.configured();
    }

    @Override
    public Completion complete(ChatRequest request) {
        return run(request, null);
    }

    @Override
    public Completion stream(ChatRequest request, Consumer<String> onDelta) {
        return run(request, onDelta);
    }

    private Completion run(ChatRequest request, Consumer<String> onDelta) {
        if (!available()) throw new AiException(AiException.Kind.DISABLED, "AI gateway isn't configured");
        List<String> models = properties.modelsFor(request.tier());
        if (models.isEmpty()) throw new AiException(AiException.Kind.DISABLED, "No models configured for " + request.tier());

        AiException last = null;
        for (String model : models) {
            long started = System.nanoTime();
            var sent = new boolean[] {false};
            try {
                Completion completion = onDelta == null
                        ? callOnce(request, model, started)
                        : streamOnce(request, model, started, delta -> {
                            sent[0] = true;
                            onDelta.accept(delta);
                        });
                usage.record(new UsageRecorder.Call(request.promptId(), request.promptVersion(), request.tier(),
                        completion.model(), completion.inputTokens(), completion.outputTokens(), completion.latencyMs(), true, null));
                return completion;
            } catch (CallFailed failure) {
                long latency = elapsedMs(started);
                usage.record(new UsageRecorder.Call(request.promptId(), request.promptVersion(), request.tier(), model,
                        0, 0, latency, false, failure.getMessage()));
                last = new AiException(AiException.Kind.UNAVAILABLE, model + ": " + failure.getMessage(), failure);
                if (!failure.retryable || sent[0]) throw last;
                log.warn("Model {} failed for {} ({}), trying the next one", model, request.promptId(), failure.getMessage());
            }
        }
        throw last;
    }

    private Completion callOnce(ChatRequest request, String model, long started) {
        HttpResponse<String> response = send(request, model, false, HttpResponse.BodyHandlers.ofString());
        if (response.statusCode() / 100 != 2) throw CallFailed.fromStatus(response.statusCode(), response.body());
        try {
            JsonNode body = json.readTree(response.body());
            String text = body.path("choices").path(0).path("message").path("content").asText(null);
            if (text == null) throw new CallFailed("response has no message content", true);
            JsonNode tokens = body.path("usage");
            return new Completion(text, body.path("model").asText(model), tokens.path("prompt_tokens").asInt(),
                    tokens.path("completion_tokens").asInt(), elapsedMs(started));
        } catch (IOException e) {
            throw new CallFailed("unreadable response: " + e.getMessage(), true);
        }
    }

    private Completion streamOnce(ChatRequest request, String model, long started, Consumer<String> onDelta) {
        HttpResponse<InputStream> response = send(request, model, true, HttpResponse.BodyHandlers.ofInputStream());
        if (response.statusCode() / 100 != 2) {
            String body;
            try (InputStream in = response.body()) {
                body = new String(in.readAllBytes(), StandardCharsets.UTF_8);
            } catch (IOException e) {
                body = "";
            }
            throw CallFailed.fromStatus(response.statusCode(), body);
        }
        var text = new StringBuilder();
        String servedBy = model;
        int input = 0;
        int output = 0;
        try (var reader = new BufferedReader(new InputStreamReader(response.body(), StandardCharsets.UTF_8))) {
            String line;
            while ((line = reader.readLine()) != null) {
                if (!line.startsWith("data:")) continue;
                String data = line.substring(5).trim();
                if (data.equals("[DONE]")) break;
                if (data.isEmpty()) continue;
                JsonNode chunk = json.readTree(data);
                servedBy = chunk.path("model").asText(servedBy);
                String delta = chunk.path("choices").path(0).path("delta").path("content").asText("");
                if (!delta.isEmpty()) {
                    text.append(delta);
                    onDelta.accept(delta);
                }
                JsonNode tokens = chunk.path("usage");
                if (tokens.isObject()) {
                    input = tokens.path("prompt_tokens").asInt(input);
                    output = tokens.path("completion_tokens").asInt(output);
                }
            }
        } catch (IOException e) {
            throw new CallFailed("stream broke: " + e.getMessage(), true);
        }
        return new Completion(text.toString(), servedBy, input, output, elapsedMs(started));
    }

    private <T> HttpResponse<T> send(ChatRequest request, String model, boolean stream, HttpResponse.BodyHandler<T> handler) {
        String body;
        try {
            body = json.writeValueAsString(payload(request, model, stream));
        } catch (IOException e) {
            throw new IllegalStateException("Couldn't encode the request", e);
        }
        HttpRequest http = HttpRequest.newBuilder(endpoint())
                .timeout(properties.requestTimeout())
                .header("Authorization", "Bearer " + properties.apiKey())
                .header("Content-Type", "application/json")
                .header("Accept", stream ? "text/event-stream" : "application/json")
                .POST(HttpRequest.BodyPublishers.ofString(body))
                .build();
        try {
            return this.http.send(http, handler);
        } catch (HttpTimeoutException e) {
            throw new CallFailed("timed out after " + properties.requestTimeout().toMillis() + " ms", true);
        } catch (IOException e) {
            throw new CallFailed("connection failed: " + e.getMessage(), true);
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
            throw new CallFailed("interrupted", false);
        }
    }

    ObjectNode payload(ChatRequest request, String model, boolean stream) {
        ObjectNode root = json.createObjectNode();
        root.put("model", model);
        root.put("temperature", request.temperature());
        root.put("max_tokens", request.maxTokens());
        ArrayNode messages = root.putArray("messages");
        for (Message message : request.messages()) {
            messages.addObject().put("role", message.role().name().toLowerCase(Locale.ROOT)).put("content", message.content());
        }
        if (request.jsonSchema() != null) {
            ObjectNode format = root.putObject("response_format");
            format.put("type", "json_schema");
            ObjectNode schema = format.putObject("json_schema");
            schema.put("name", request.promptId().replaceAll("[^A-Za-z0-9_-]", "_"));
            schema.put("strict", true);
            schema.set("schema", request.jsonSchema());
        }
        if (stream) {
            root.put("stream", true);
            root.putObject("stream_options").put("include_usage", true);
        }
        return root;
    }

    private URI endpoint() {
        String base = properties.baseUrl().replaceAll("/+$", "");
        return URI.create(base.endsWith("/v1") ? base + "/chat/completions" : base + "/v1/chat/completions");
    }

    private static long elapsedMs(long startedNanos) {
        return (System.nanoTime() - startedNanos) / 1_000_000;
    }

    /** One model's failure; {@code retryable} says whether the next model is worth trying. */
    static final class CallFailed extends RuntimeException {
        final boolean retryable;

        CallFailed(String message, boolean retryable) {
            super(message);
            this.retryable = retryable;
        }

        static CallFailed fromStatus(int status, String body) {
            boolean retryable = status == 408 || status == 409 || status == 429 || status >= 500;
            String detail = body == null ? "" : body.length() > 200 ? body.substring(0, 200) : body;
            return new CallFailed("HTTP " + status + " " + detail, retryable);
        }
    }
}
