import java.net.InetAddress;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import javax.management.MBeanOperationInfo;
import javax.management.MBeanServerConnection;
import javax.management.ObjectName;
import javax.management.remote.JMXConnector;
import javax.management.remote.JMXConnectorFactory;
import javax.management.remote.JMXServiceURL;

/**
 * Remote JMX client for the target's own RMI connector, used through the
 * container's non-loopback address.
 *
 *   VsJmxProbe <port>                    no credentials
 *   VsJmxProbe <port> <user> <password>  String[] {user, password}
 *
 * Steps, one output line each:
 *   connect     JMXConnectorFactory.connect()
 *   read        attributes of java.lang:type=Runtime and Catalina:type=Server
 *   operations  the DiagnosticCommand operations that load or run code, as
 *               listed by its MBeanInfo (none of them is invoked)
 *   invoke      DiagnosticCommand.vmVersion, which only returns a string
 *   create      registers a javax.management.loading.MLet under
 *               vulnsuite:type=VsProbeMLet and unregisters it again; no URL
 *               is added to it and nothing is loaded through it
 */
public class VsJmxProbe {
    public static void main(String[] args) throws Exception {
        String port = args[0];
        String ip = InetAddress.getLocalHost().getHostAddress();
        System.out.println("client: " + (args.length > 2 ? args[1] : "anonymous"));
        System.out.println("target: non-loopback " + (InetAddress.getByName(ip).isLoopbackAddress() ? "no" : "yes"));
        JMXServiceURL url = new JMXServiceURL("service:jmx:rmi:///jndi/rmi://" + ip + ":" + port + "/jmxrmi");
        Map<String, Object> env = new HashMap<>();
        if (args.length > 2) {
            env.put(JMXConnector.CREDENTIALS, new String[] {args[1], args[2]});
        }
        JMXConnector c;
        try {
            c = JMXConnectorFactory.connect(url, env);
        } catch (Throwable t) {
            System.out.println("connect: " + why(t));
            return;
        }
        MBeanServerConnection m = c.getMBeanServerConnection();
        System.out.println("connect: ok");

        try {
            Object vm = m.getAttribute(new ObjectName("java.lang:type=Runtime"), "VmName");
            Object info = m.getAttribute(new ObjectName("Catalina:type=Server"), "serverInfo");
            System.out.println("read: VmName=" + vm + " serverInfo=" + info);
        } catch (Throwable t) {
            System.out.println("read: " + why(t));
        }

        ObjectName dcmd = new ObjectName("com.sun.management:type=DiagnosticCommand");
        try {
            List<String> found = new ArrayList<>();
            for (String want : new String[] {"jvmtiAgentLoad", "compilerDirectivesAdd", "vmSystemProperties"}) {
                for (MBeanOperationInfo op : m.getMBeanInfo(dcmd).getOperations()) {
                    if (op.getName().equals(want)) {
                        found.add(want);
                    }
                }
            }
            System.out.println("operations: " + String.join(" ", found));
        } catch (Throwable t) {
            System.out.println("operations: " + why(t));
        }

        try {
            Object out = m.invoke(dcmd, "vmVersion", new Object[0], new String[0]);
            System.out.println("invoke: vmVersion=" + String.valueOf(out).trim().replaceAll("\\s*\\n\\s*", " / "));
        } catch (Throwable t) {
            System.out.println("invoke: " + why(t));
        }

        ObjectName mlet = new ObjectName("vulnsuite:type=VsProbeMLet");
        try {
            m.createMBean("javax.management.loading.MLet", mlet);
            boolean there = m.isRegistered(mlet);
            m.unregisterMBean(mlet);
            System.out.println("create: MLet registered=" + there + " removed=" + !m.isRegistered(mlet));
        } catch (Throwable t) {
            System.out.println("create: " + why(t));
        }
        c.close();
    }

    private static String why(Throwable t) {
        Throwable x = t;
        while (x.getCause() != null && !(x instanceof SecurityException)) {
            x = x.getCause();
        }
        return "refused " + x.getClass().getName() + ": " + x.getMessage();
    }
}
