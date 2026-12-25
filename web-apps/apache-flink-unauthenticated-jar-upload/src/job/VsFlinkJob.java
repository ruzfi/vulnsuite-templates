import java.io.ByteArrayOutputStream;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;

/**
 * Entry class of the jar the verify probe uploads. It is not a Flink job: it
 * uses no Flink API and builds no pipeline. Flink calls main() in the
 * JobManager when the jar is run through the REST API, main() runs one fixed
 * shell command and throws, and the REST handler returns the exception
 * message to the caller.
 */
public class VsFlinkJob {
    public static void main(String[] args) throws Exception {
        String nonce = args.length > 0 ? args[0] : "none";
        if (!nonce.matches("[a-z0-9]{1,32}")) {
            nonce = "invalid";
        }
        Process p = new ProcessBuilder("sh", "-c", "echo vs-flink-$((7*191)) by $(id -un)")
                .redirectErrorStream(true)
                .start();
        ByteArrayOutputStream buf = new ByteArrayOutputStream();
        try (InputStream in = p.getInputStream()) {
            in.transferTo(buf);
        }
        p.waitFor();
        String out = new String(buf.toByteArray(), StandardCharsets.UTF_8).trim();
        throw new IllegalStateException("vs-flink-job nonce=" + nonce + " output=[" + out + "]");
    }
}
