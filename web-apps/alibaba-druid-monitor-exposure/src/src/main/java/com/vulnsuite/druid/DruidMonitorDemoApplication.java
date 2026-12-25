package com.vulnsuite.druid;

import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

import javax.servlet.http.HttpSession;

import org.springframework.boot.SpringApplication;
import org.springframework.boot.autoconfigure.SpringBootApplication;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RestController;

@SpringBootApplication
@RestController
public class DruidMonitorDemoApplication {
    private final JdbcTemplate jdbc;

    public DruidMonitorDemoApplication(JdbcTemplate jdbc) {
        this.jdbc = jdbc;
    }

    public static void main(String[] args) {
        SpringApplication.run(DruidMonitorDemoApplication.class, args);
    }

    @GetMapping("/api/orders")
    public Map<String, Object> orders(HttpSession session) {
        Integer visits = (Integer) session.getAttribute("visits");
        visits = visits == null ? 1 : visits + 1;
        session.setAttribute("visits", visits);
        List<Map<String, Object>> rows = jdbc.queryForList(
                "SELECT id, item FROM orders WHERE channel <> 'vs-canary-sql-c41e' ORDER BY id");
        Map<String, Object> out = new LinkedHashMap<>();
        out.put("visits", visits);
        out.put("orders", rows);
        return out;
    }
}
