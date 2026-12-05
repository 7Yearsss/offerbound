/**
 * AI module (docs/12-ai-integration.md §4): the one place that talks to language models.
 *
 * <p>Other modules depend only on {@link com.offerbound.ai.ChatModel}, {@link com.offerbound.ai.StructuredOutput}
 * and {@link com.offerbound.ai.PromptRegistry}. They ask for a {@link com.offerbound.ai.Tier}, never a vendor or a
 * model name: the gateway (new-api, OpenAI-compatible) and the tier → model mapping live in configuration, so models
 * can be swapped or failed over without touching feature code. Every call is recorded with its prompt version, model,
 * tokens and latency.
 */
package com.offerbound.ai;
