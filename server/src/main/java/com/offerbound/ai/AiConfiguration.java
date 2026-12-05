package com.offerbound.ai;

import com.fasterxml.jackson.databind.ObjectMapper;
import org.springframework.boot.context.properties.EnableConfigurationProperties;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.core.io.ResourceLoader;
import org.springframework.jdbc.core.simple.JdbcClient;

@Configuration(proxyBeanMethods = false)
@EnableConfigurationProperties(AiProperties.class)
class AiConfiguration {

    @Bean
    UsageRecorder aiUsageRecorder(JdbcClient jdbc) {
        return new JdbcUsageRecorder(jdbc);
    }

    @Bean
    ChatModel chatModel(AiProperties properties, ObjectMapper json, UsageRecorder usage) {
        return new GatewayChatModel(properties, json, usage);
    }

    @Bean
    StructuredOutput structuredOutput(ChatModel model, ObjectMapper json) {
        return new StructuredOutput(model, json);
    }

    @Bean
    PromptRegistry promptRegistry(ResourceLoader resources) {
        return new PromptRegistry(resources);
    }
}
