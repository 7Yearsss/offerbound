package com.offerbound.ai;

/** A model call that couldn't produce a usable result. Callers fall back to their offline result. */
public class AiException extends RuntimeException {
    public enum Kind {
        /** No gateway configured. */
        DISABLED,
        /** Every model of the tier failed or timed out. */
        UNAVAILABLE,
        /** The model answered, but not in the shape asked for, even after a retry. */
        INVALID_OUTPUT
    }

    private final Kind kind;

    public AiException(Kind kind, String message) {
        super(message);
        this.kind = kind;
    }

    public AiException(Kind kind, String message, Throwable cause) {
        super(message, cause);
        this.kind = kind;
    }

    public Kind kind() {
        return kind;
    }
}
