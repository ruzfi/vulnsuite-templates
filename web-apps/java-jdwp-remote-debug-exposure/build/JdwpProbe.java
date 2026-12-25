// Verify probe, run inside the target as `java /opt/vs/JdwpProbe.java`.
// It plays the remote debugger: it attaches to the JDWP agent over the
// container's non-loopback address, pauses one Tomcat request thread at a
// breakpoint, invokes side-effect-free methods in the Tomcat JVM, then removes
// the breakpoint and detaches. It prints what happened and leaves the verdict
// to the contract.

import com.sun.jdi.Bootstrap;
import com.sun.jdi.ClassType;
import com.sun.jdi.ObjectReference;
import com.sun.jdi.ReferenceType;
import com.sun.jdi.StringReference;
import com.sun.jdi.ThreadReference;
import com.sun.jdi.Value;
import com.sun.jdi.VirtualMachine;
import com.sun.jdi.connect.AttachingConnector;
import com.sun.jdi.connect.Connector;
import com.sun.jdi.event.BreakpointEvent;
import com.sun.jdi.event.Event;
import com.sun.jdi.event.EventSet;
import com.sun.jdi.request.BreakpointRequest;
import com.sun.jdi.request.EventRequest;
import java.io.InputStream;
import java.net.ConnectException;
import java.net.HttpURLConnection;
import java.net.InetAddress;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.util.List;
import java.util.Map;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.TimeUnit;

public class JdwpProbe {
    static final String JDWP_PORT = "8000";
    static final String BREAK_CLASS = "org.apache.catalina.connector.CoyoteAdapter";
    static final String BREAK_METHOD = "service";

    static void fail(String why) {
        System.out.println("probe-error: " + why);
        System.exit(2);
    }

    static String http() {
        try {
            HttpURLConnection c = (HttpURLConnection) new URL("http://127.0.0.1:8080/").openConnection();
            c.setConnectTimeout(5000);
            c.setReadTimeout(20000);
            int status = c.getResponseCode();
            InputStream in = status < 400 ? c.getInputStream() : c.getErrorStream();
            String body = in == null ? "" : new String(in.readAllBytes(), StandardCharsets.UTF_8);
            return "http=" + status + " page=" + (body.contains("<title>Apache Tomcat/") ? "served" : "missing");
        } catch (Exception e) {
            return "http=error page=missing";
        }
    }

    static VirtualMachine attach(String host) throws Exception {
        AttachingConnector socket = null;
        for (AttachingConnector c : Bootstrap.virtualMachineManager().attachingConnectors()) {
            if (c.name().equals("com.sun.jdi.SocketAttach")) {
                socket = c;
            }
        }
        if (socket == null) {
            fail("no socket attaching connector");
        }
        Map<String, Connector.Argument> args = socket.defaultArguments();
        args.get("hostname").setValue(host);
        args.get("port").setValue(JDWP_PORT);
        args.get("timeout").setValue("5000");
        return socket.attach(args);
    }

    static String state(String host) throws Exception {
        try {
            attach(host).dispose();
            return "open";
        } catch (ConnectException e) {
            return "refused";
        }
    }

    public static void main(String[] argv) throws Exception {
        String addr = InetAddress.getLocalHost().getHostAddress();
        if (InetAddress.getByName(addr).isLoopbackAddress()) {
            fail("no non-loopback address");
        }
        System.out.println("control: " + http());

        VirtualMachine vm = null;
        for (int attempt = 0; attempt < 3 && vm == null; attempt++) {
            try {
                vm = attach(addr);
            } catch (ConnectException e) {
                Thread.sleep(500);
            }
        }
        if (vm == null) {
            System.out.println("attach: jdwp=refused loopback=" + state("127.0.0.1"));
            return;
        }

        List<ReferenceType> classes = vm.classesByName(BREAK_CLASS);
        if (classes.isEmpty()) {
            vm.dispose();
            fail(BREAK_CLASS + " not loaded");
        }
        BreakpointRequest bp = vm.eventRequestManager()
                .createBreakpointRequest(classes.get(0).methodsByName(BREAK_METHOD).get(0).location());
        bp.setSuspendPolicy(EventRequest.SUSPEND_EVENT_THREAD);
        bp.enable();

        CompletableFuture<String> request = CompletableFuture.supplyAsync(JdwpProbe::http);
        String eval = "none";
        String main = "none";
        String thread = "none";
        long deadline = System.currentTimeMillis() + 15000;
        try {
            while (System.currentTimeMillis() < deadline && eval.equals("none")) {
                EventSet events = vm.eventQueue().remove(1000);
                if (events == null) {
                    continue;
                }
                for (Event event : events) {
                    if (!(event instanceof BreakpointEvent) || !eval.equals("none")) {
                        continue;
                    }
                    ThreadReference t = ((BreakpointEvent) event).thread();
                    thread = t.name().replaceAll("-\\d+$", "");
                    int single = ObjectReference.INVOKE_SINGLE_THREADED;

                    ClassType math = (ClassType) vm.classesByName("java.lang.Math").get(0);
                    Value product = math.invokeMethod(t,
                            math.methodsByName("multiplyExact", "(II)I").get(0),
                            List.of(vm.mirrorOf(7), vm.mirrorOf(191)), single);
                    ClassType string = (ClassType) vm.classesByName("java.lang.String").get(0);
                    StringReference digits = (StringReference) string.invokeMethod(t,
                            string.methodsByName("valueOf", "(I)Ljava/lang/String;").get(0),
                            List.of(product), single);
                    StringReference marker = (StringReference) vm.mirrorOf("vs-jdwp-").invokeMethod(t,
                            string.methodsByName("concat").get(0), List.of(digits), single);
                    eval = marker.value();

                    ClassType system = (ClassType) vm.classesByName("java.lang.System").get(0);
                    StringReference command = (StringReference) system.invokeMethod(t,
                            system.methodsByName("getProperty", "(Ljava/lang/String;)Ljava/lang/String;").get(0),
                            List.of(vm.mirrorOf("sun.java.command")), single);
                    main = command.value().split(" ")[0];
                }
                bp.disable();
                events.resume();
            }
        } finally {
            vm.eventRequestManager().deleteAllBreakpoints();
            vm.resume();
            String name = vm.name();
            vm.dispose();
            System.out.println("attach: jdwp=open via=non-loopback vm=" + name.replace(' ', '_')
                    + " thread=" + thread + " eval=" + eval + " main=" + main
                    + " " + request.get(30, TimeUnit.SECONDS));
        }
    }
}
