package com.offerbound.catalog;

import org.springframework.boot.context.properties.ConfigurationProperties;
import org.springframework.core.io.Resource;

@ConfigurationProperties("offerbound.catalog")
public record CatalogProperties(Resource source, boolean importOnStartup) {}
