<?php
// Asks phpMyAdmin for the seeded row of vsdb.vs_marker three ways: with no
// credentials, after a login with a wrong password, and after a login with
// the database account. A login is only attempted when the login form is
// served. Each query is a POST to the SQL route with the page's CSRF token.
$base = 'http://127.0.0.1/index.php';
$jar = tempnam(sys_get_temp_dir(), 'vs');
register_shutdown_function('unlink', $jar);

function request($url, $post = null)
{
    global $jar;
    $ch = curl_init($url);
    curl_setopt_array($ch, [
        CURLOPT_RETURNTRANSFER => true,
        CURLOPT_FOLLOWLOCATION => true,
        CURLOPT_COOKIEJAR => $jar,
        CURLOPT_COOKIEFILE => $jar,
        CURLOPT_TIMEOUT => 30,
    ]);
    if ($post !== null) {
        curl_setopt($ch, CURLOPT_POSTFIELDS, http_build_query($post));
    }
    $body = (string) curl_exec($ch);
    $code = curl_getinfo($ch, CURLINFO_HTTP_CODE);
    curl_close($ch);
    return [$code, $body];
}

function field($body, $name)
{
    if (preg_match('/name="' . $name . '" value="([^"]*)"/', $body, $m)) {
        return html_entity_decode($m[1], ENT_QUOTES);
    }
    return '';
}

function page($body)
{
    $form = strpos($body, 'name="pma_username"') !== false;
    $in = (bool) preg_match('/logged_in:true/', $body);
    $user = preg_match('/user:"([^"]*)"/', $body, $m) ? $m[1] : '-';
    return sprintf('login_form=%s signed_in=%s user=%s', $form ? 'yes' : 'no', $in ? 'yes' : 'no', $in ? $user : '-');
}

function query($label, $token)
{
    global $base;
    list($code, $body) = request($base . '?route=/sql', [
        'db' => 'vsdb',
        'sql_query' => 'SELECT token, CURRENT_USER() AS who FROM vs_marker WHERE id = 1',
        'ajax_request' => 'true',
        'token' => $token,
    ]);
    $json = json_decode($body, true);
    $html = is_array($json) ? (string) ($json['message'] ?? '') : '';
    $who = preg_match('/>(root@[^<]*)</', $html, $m) ? $m[1] : '-';
    if (! is_array($json)) {
        $answer = 'other';
    } elseif (! empty($json['success'])) {
        $answer = 'rows';
    } else {
        $answer = isset($json['redirect_flag']) ? 'login-required' : 'refused';
    }
    printf(
        "%s: %d answer=%s marker=%s who=%s\n",
        $label,
        $code,
        $answer,
        strpos($body, 'vs-canary-7c2e91b4a6d0') !== false ? 'read' : 'absent',
        $who
    );
}

function login($password)
{
    global $base;
    list(, $body) = request($base);
    list(, $body) = request($base . '?route=/', [
        'pma_username' => 'root',
        'pma_password' => $password,
        'server' => '1',
        'set_session' => field($body, 'set_session'),
        'token' => field($body, 'token'),
    ]);
    return $body;
}

for ($i = 0; ; $i++) {
    list($code, $body) = request($base);
    if ($code === 200 && field($body, 'token') !== '') {
        break;
    }
    if ($i >= 30) {
        echo "anonymous: no phpMyAdmin page\n";
        exit(2);
    }
    sleep(2);
}
printf("anonymous: %d %s\n", $code, page($body));
query('anonymous-query', field($body, 'token'));

if (strpos($body, 'name="pma_username"') === false) {
    exit(0);
}

$body = login('vs-wrong-password');
printf("wrong-password: %s\n", page($body));
query('wrong-password-query', field($body, 'token'));

$body = login('vs-9Kq4TzR2mWc7XhB5');
printf("login: %s\n", page($body));
query('credentialed-query', field($body, 'token'));
