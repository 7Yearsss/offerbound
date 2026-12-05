package com.offerbound.ai;

import java.io.IOException;
import java.io.UncheckedIOException;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.util.HexFormat;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;
import java.util.regex.Matcher;
import java.util.regex.Pattern;
import org.springframework.core.io.Resource;
import org.springframework.core.io.ResourceLoader;

/**
 * Prompts live in the repository as {@code src/main/resources/prompts/<id>.md}, reviewed like code. Each prompt's
 * version is a hash of its text, recorded with every call, so a quality or cost change can be traced to the edit
 * that caused it.
 */
public class PromptRegistry {
    private static final Pattern VARIABLE = Pattern.compile("\\{\\{\\s*([a-zA-Z0-9_]+)\\s*}}");

    private final ResourceLoader resources;
    private final Map<String, Prompt> cache = new ConcurrentHashMap<>();

    public PromptRegistry(ResourceLoader resources) {
        this.resources = resources;
    }

    public record Prompt(String id, String version, String template) {
        /** Fills {@code {{name}}} placeholders. A placeholder without a value is a bug, so it fails loudly. */
        public String render(Map<String, String> values) {
            Matcher matcher = VARIABLE.matcher(template);
            var out = new StringBuilder();
            while (matcher.find()) {
                String name = matcher.group(1);
                String value = values.get(name);
                if (value == null) throw new IllegalArgumentException("Prompt " + id + " needs a value for " + name);
                matcher.appendReplacement(out, Matcher.quoteReplacement(value));
            }
            matcher.appendTail(out);
            return out.toString();
        }
    }

    public Prompt get(String id) {
        if (!id.matches("[a-z0-9-]+(/[a-z0-9-]+)*")) throw new IllegalArgumentException("Bad prompt id: " + id);
        return cache.computeIfAbsent(id, this::load);
    }

    private Prompt load(String id) {
        Resource resource = resources.getResource("classpath:prompts/" + id + ".md");
        if (!resource.exists()) throw new IllegalArgumentException("No prompt " + id);
        try {
            String text = resource.getContentAsString(StandardCharsets.UTF_8);
            return new Prompt(id, version(text), text);
        } catch (IOException e) {
            throw new UncheckedIOException(e);
        }
    }

    static String version(String text) {
        try {
            byte[] digest = MessageDigest.getInstance("SHA-256").digest(text.getBytes(StandardCharsets.UTF_8));
            return HexFormat.of().formatHex(digest, 0, 4);
        } catch (NoSuchAlgorithmException e) {
            throw new IllegalStateException(e);
        }
    }
}
