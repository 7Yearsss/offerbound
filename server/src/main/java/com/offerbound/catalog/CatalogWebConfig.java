package com.offerbound.catalog;

import org.springframework.boot.web.servlet.FilterRegistrationBean;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.web.filter.ShallowEtagHeaderFilter;

@Configuration
class CatalogWebConfig {
    /** ETags on catalog responses: the app sends If-None-Match and usually gets a 304. */
    @Bean
    FilterRegistrationBean<ShallowEtagHeaderFilter> catalogEtags() {
        var registration = new FilterRegistrationBean<>(new ShallowEtagHeaderFilter());
        registration.addUrlPatterns("/api/v1/catalog/*");
        return registration;
    }
}
