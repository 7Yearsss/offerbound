package com.offerbound.ai;

import com.fasterxml.jackson.core.JsonProcessingException;
import com.fasterxml.jackson.databind.DeserializationFeature;
import com.fasterxml.jackson.databind.ObjectMapper;
import jakarta.validation.ConstraintViolation;
import jakarta.validation.Validation;
import jakarta.validation.Validator;
import java.util.ArrayList;
import java.util.List;
import java.util.Locale;
import java.util.Set;
import java.util.function.Function;
import java.util.stream.Collectors;
import org.hibernate.validator.HibernateValidator;

/**
 * Asks for JSON, parses it into a record and validates it (bean validation plus an optional check of the caller's,
 * such as "every evidence quote is really in the answer"). On a bad result it retries once, telling the model exactly
 * what was wrong; a second bad result is an {@link AiException} of kind INVALID_OUTPUT, and the caller falls back.
 */
public class StructuredOutput {
    private final ChatModel model;
    private final ObjectMapper json;
    private final Validator validator;

    public StructuredOutput(ChatModel model, ObjectMapper json) {
        this.model = model;
        this.json = json.copy().configure(DeserializationFeature.FAIL_ON_UNKNOWN_PROPERTIES, false);
        this.validator = englishValidator();
    }

    /**
     * Problems are sent back to the model, so their wording must not follow the server's locale: a server running
     * in Chinese would otherwise send "最大不能超过2" into an English prompt.
     */
    private static Validator englishValidator() {
        return Validation.byProvider(HibernateValidator.class)
                .configure()
                .defaultLocale(Locale.ENGLISH)
                .locales(Locale.ENGLISH)
                .buildValidatorFactory()
                .getValidator();
    }

    public record Result<T>(T value, ChatModel.Completion completion, int attempts) {}

    public <T> Result<T> call(ChatModel.ChatRequest request, Class<T> type) {
        return call(request, type, value -> List.of());
    }

    /** {@code check} returns the problems it found in a parsed value; an empty list means it's acceptable. */
    public <T> Result<T> call(ChatModel.ChatRequest request, Class<T> type, Function<T, List<String>> check) {
        ChatModel.ChatRequest current = request;
        List<String> problems = List.of();
        for (int attempt = 1; attempt <= 2; attempt++) {
            ChatModel.Completion completion = model.complete(current);
            String text = stripFences(completion.text());
            try {
                T value = json.readValue(text, type);
                problems = new ArrayList<>(violations(validator.validate(value)));
                problems.addAll(check.apply(value));
                if (problems.isEmpty()) return new Result<>(value, completion, attempt);
            } catch (JsonProcessingException e) {
                problems = List.of("The response wasn't valid JSON for the schema: " + e.getOriginalMessage());
            }
            var retry = new ArrayList<>(request.messages());
            retry.add(ChatModel.Message.assistant(completion.text()));
            retry.add(ChatModel.Message.user("""
                    That response can't be used. Fix these problems and answer again with only the JSON object:
                    - %s""".formatted(String.join("\n- ", problems))));
            current = request.withMessages(retry);
        }
        throw new AiException(AiException.Kind.INVALID_OUTPUT,
                request.promptId() + " gave unusable output twice: " + String.join("; ", problems));
    }

    private static <T> List<String> violations(Set<ConstraintViolation<T>> violations) {
        return violations.stream()
                .map(v -> v.getPropertyPath() + " " + v.getMessage())
                .sorted()
                .collect(Collectors.toList());
    }

    /** Some models wrap JSON in a Markdown code fence even when asked not to. */
    static String stripFences(String text) {
        String trimmed = text.strip();
        if (!trimmed.startsWith("```")) return trimmed;
        int firstLine = trimmed.indexOf('\n');
        int end = trimmed.lastIndexOf("```");
        if (firstLine < 0 || end <= firstLine) return trimmed;
        return trimmed.substring(firstLine + 1, end).strip();
    }
}
