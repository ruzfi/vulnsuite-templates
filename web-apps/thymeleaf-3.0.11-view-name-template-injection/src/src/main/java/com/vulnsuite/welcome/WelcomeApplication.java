package com.vulnsuite.welcome;

import org.springframework.boot.SpringApplication;
import org.springframework.boot.autoconfigure.SpringBootApplication;
import org.springframework.stereotype.Controller;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.RequestParam;

@SpringBootApplication
@Controller
public class WelcomeApplication {

    public static void main(String[] args) {
        SpringApplication.run(WelcomeApplication.class, args);
    }

    @GetMapping("/")
    public String index() {
        return "index";
    }

    @GetMapping("/path")
    public String path(@RequestParam(defaultValue = "en") String lang) {
        return "user/" + lang + "/welcome";
    }

    @GetMapping("/doc/{document}")
    public void doc(@PathVariable String document) {
    }
}
