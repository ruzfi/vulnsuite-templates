<?php
// Verify probe, run inside the target as `php -n /opt/vs/dbgp_probe.php`.
// It plays the debugging client: it listens on the container's non-loopback
// address, requests the page from Apache and names that address in
// X-Forwarded-For. It prints what happened and leaves the verdict to the
// contract.

const DBGP_PORT = 9003;
const WAIT_SECONDS = 5;

function fail(string $why): void
{
    echo "probe-error: $why\n";
    exit(2);
}

function http_open(string $path, string $client)
{
    $c = @stream_socket_client('tcp://127.0.0.1:80', $errno, $errstr, 5);
    if ($c === false) {
        fail("web server unreachable: $errstr");
    }
    fwrite($c, "GET $path HTTP/1.1\r\nHost: localhost\r\nX-Forwarded-For: $client\r\nConnection: close\r\n\r\n");
    return $c;
}

function http_finish($c): string
{
    stream_set_timeout($c, 10);
    $raw = stream_get_contents($c);
    fclose($c);
    $status = preg_match('~^HTTP/1\.[01] (\d{3})~', $raw, $m) ? $m[1] : 'none';
    $page = str_contains($raw, 'stock-total=6') ? 'served' : 'missing';
    $cookie = preg_match('~^Set-Cookie: XDEBUG_SESSION=~mi', $raw) ? 'set' : 'none';
    return "http=$status page=$page session-cookie=$cookie";
}

function dbgp_read($d): string
{
    $buf = '';
    while (substr_count($buf, "\0") < 2) {
        $chunk = fread($d, 8192);
        if ($chunk === false || $chunk === '') {
            break;
        }
        $buf .= $chunk;
    }
    $parts = explode("\0", $buf);
    return $parts[1] ?? '';
}

function accept_debugger($listener)
{
    $read = [$listener];
    $write = $except = null;
    if (stream_select($read, $write, $except, WAIT_SECONDS) < 1) {
        return false;
    }
    return stream_socket_accept($listener, 1, $peer);
}

$addr = gethostbyname(gethostname());
if (!filter_var($addr, FILTER_VALIDATE_IP) || str_starts_with($addr, '127.')) {
    fail('no non-loopback address');
}
$listener = @stream_socket_server("tcp://$addr:" . DBGP_PORT, $errno, $errstr);
if ($listener === false) {
    fail("cannot listen: $errstr");
}

$http = http_open('/index.php', $addr);
$d = accept_debugger($listener);
if ($d !== false) {
    fwrite($d, "detach -i 1\0");
    fclose($d);
}
echo 'control: connect-back=' . ($d !== false ? 'yes' : 'none') . ' ' . http_finish($http) . "\n";

$http = http_open('/index.php?XDEBUG_SESSION_START=vsprobe', $addr);
$d = accept_debugger($listener);
if ($d === false) {
    echo 'trigger: connect-back=none ' . http_finish($http) . "\n";
    exit(0);
}
stream_set_timeout($d, 5);
$init = dbgp_read($d);
$engine = preg_match('~<engine version="([^"]+)"~', $init, $m) ? $m[1] : 'unknown';
$file = preg_match('~fileuri="([^"]+)"~', $init, $m) ? $m[1] : 'unknown';
$code = 'md5("vs-xdebug-" . (7 * 191)) . ":" . php_sapi_name()';
fwrite($d, 'eval -i 1 -- ' . base64_encode($code) . "\0");
$reply = dbgp_read($d);
$value = preg_match('~<property[^>]*encoding="base64"[^>]*><!\[CDATA\[([^\]]*)\]\]>~', $reply, $m)
    ? base64_decode($m[1])
    : 'none';
fwrite($d, "detach -i 2\0");
dbgp_read($d);
fclose($d);
echo "trigger: connect-back=yes engine=$engine file=$file eval=$value " . http_finish($http) . "\n";
