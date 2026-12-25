package com.vulnsuite.heapdump;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.SpringApplication;
import org.springframework.boot.autoconfigure.SpringBootApplication;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RestController;

// A stock Spring Boot web app with Actuator on the classpath and no Spring
// Security. It keeps a database password and an API key in memory, as any app
// with configured credentials does, and never returns them over HTTP. Which
// actuator endpoints are served is a deployment setting, driven here per state
// by the MANAGEMENT_ENDPOINTS_WEB_EXPOSURE_INCLUDE environment variable.
@SpringBootApplication
@RestController
public class HeapdumpDemoApplication {
    @Value("${app.datasource.password}")
    private String datasourcePassword;

    @Value("${app.payments.api-key}")
    private String paymentsApiKey;

    public static void main(String[] args) {
        SpringApplication.run(HeapdumpDemoApplication.class, args);
    }

    @GetMapping("/")
    public String index() {
        int loaded = (datasourcePassword.isEmpty() ? 0 : 1) + (paymentsApiKey.isEmpty() ? 0 : 1);
        return "inventory-service up, credentials loaded: " + loaded + "\n";
    }
}
