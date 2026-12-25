// vs-mailhog-probe: seed and verify helper for the MailHog target.
//
//	vs-mailhog-probe --seed
//	    deliver the canary message over SMTP on loopback (1025).
//	vs-mailhog-probe [--control user:password]
//	    deliver one probe message over SMTP, then act as an anonymous HTTP
//	    client on the container's non-loopback address: open the UI, list the
//	    mailbox, read the probe message and delete it. With --control the same
//	    read and delete are repeated with the credential afterwards.
//
// Only the probe's own message is ever deleted; the canary is only read.
package main

import (
	"bufio"
	"encoding/json"
	"flag"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/url"
	"os"
	"strings"
	"time"
)

const (
	canary     = "vs-canary-8c41e7d05b3a"
	probeToken = "vs-mailhog-probe-1337"
)

func fail(format string, a ...interface{}) {
	fmt.Printf("error: "+format+"\n", a...)
	os.Exit(1)
}

func expect(r *bufio.Reader, code string) string {
	for {
		line, err := r.ReadString('\n')
		if err != nil {
			fail("smtp read: %v", err)
		}
		line = strings.TrimRight(line, "\r\n")
		if len(line) < 4 || line[:3] != code {
			fail("smtp: wanted %s, got %q", code, line)
		}
		if line[3] == ' ' {
			return line[4:]
		}
	}
}

func deliver(host, from, to, subject, body string) string {
	c, err := net.DialTimeout("tcp", net.JoinHostPort(host, "1025"), 10*time.Second)
	if err != nil {
		fail("smtp dial: %v", err)
	}
	defer c.Close()
	c.SetDeadline(time.Now().Add(20 * time.Second))
	r := bufio.NewReader(c)
	expect(r, "220")
	fmt.Fprintf(c, "HELO vs-probe.invalid\r\n")
	expect(r, "250")
	fmt.Fprintf(c, "MAIL FROM:<%s>\r\n", from)
	expect(r, "250")
	fmt.Fprintf(c, "RCPT TO:<%s>\r\n", to)
	expect(r, "250")
	fmt.Fprintf(c, "DATA\r\n")
	expect(r, "354")
	fmt.Fprintf(c, "From: %s\r\nTo: %s\r\nSubject: %s\r\nContent-Type: text/plain; charset=us-ascii\r\n\r\n%s\r\n.\r\n", from, to, subject, body)
	reply := expect(r, "250")
	fmt.Fprintf(c, "QUIT\r\n")
	const prefix = "Ok: queued as "
	if !strings.HasPrefix(reply, prefix) {
		fail("smtp: unexpected reply %q", reply)
	}
	return strings.TrimPrefix(reply, prefix)
}

func nonLoopback() string {
	addrs, err := net.InterfaceAddrs()
	if err != nil {
		fail("interfaces: %v", err)
	}
	for _, a := range addrs {
		if n, ok := a.(*net.IPNet); ok && !n.IP.IsLoopback() && n.IP.To4() != nil {
			return n.IP.String()
		}
	}
	fail("no non-loopback IPv4 address")
	return ""
}

type client struct {
	base, user, password string
}

func (c client) do(method, path string) (int, string, string) {
	req, err := http.NewRequest(method, c.base+path, nil)
	if err != nil {
		fail("request: %v", err)
	}
	if c.user != "" {
		req.SetBasicAuth(c.user, c.password)
	}
	hc := &http.Client{Timeout: 15 * time.Second}
	resp, err := hc.Do(req)
	if err != nil {
		fail("%s %s: %v", method, path, err)
	}
	defer resp.Body.Close()
	b, _ := io.ReadAll(io.LimitReader(resp.Body, 1<<20))
	return resp.StatusCode, resp.Header.Get("WWW-Authenticate"), string(b)
}

func yes(b bool) string {
	if b {
		return "yes"
	}
	return "no"
}

func refused(status int, challenge string) string {
	return fmt.Sprintf("%d challenge %q", status, challenge)
}

func (c client) list(who string) {
	status, challenge, body := c.do("GET", "/api/v2/messages")
	if status != 200 {
		fmt.Printf("%s list: %s\n", who, refused(status, challenge))
		return
	}
	var v struct {
		Total int `json:"total"`
	}
	if err := json.Unmarshal([]byte(body), &v); err != nil {
		fail("list: %v", err)
	}
	fmt.Printf("%s list: 200 total %d canary %s probe %s\n", who, v.Total,
		yes(strings.Contains(body, canary)), yes(strings.Contains(body, probeToken)))
}

func (c client) read(who, id string) {
	status, challenge, body := c.do("GET", "/api/v1/messages/"+url.PathEscape(id))
	switch status {
	case 200:
		fmt.Printf("%s read: 200 probe %s\n", who, yes(strings.Contains(body, probeToken)))
	case 404:
		fmt.Printf("%s read: 404\n", who)
	default:
		fmt.Printf("%s read: %s\n", who, refused(status, challenge))
	}
}

func (c client) remove(who, id string) {
	status, challenge, _ := c.do("DELETE", "/api/v1/messages/"+url.PathEscape(id))
	if status == 200 {
		fmt.Printf("%s delete: 200\n", who)
		return
	}
	fmt.Printf("%s delete: %s\n", who, refused(status, challenge))
}

func main() {
	seed := flag.Bool("seed", false, "deliver the canary message and exit")
	control := flag.String("control", "", "user:password for the control pass")
	flag.Parse()

	if *seed {
		deliver("127.0.0.1", "no-reply@shop.example", "alice@customer.example",
			"Reset your password",
			"Hello Alice,\r\n\r\nUse this link to choose a new password:\r\n\r\nhttp://shop.example/reset/"+canary+"\r\n")
		fmt.Println("seeded")
		return
	}

	ip := nonLoopback()
	fmt.Println("target: non-loopback yes")
	id := deliver(ip, "vs-probe@probe.example", "vs-probe@probe.example",
		"vulnsuite probe", "token "+probeToken+"\r\n")
	fmt.Println("smtp: probe message queued")

	anon := client{base: "http://" + net.JoinHostPort(ip, "8025")}
	status, challenge, body := anon.do("GET", "/")
	if status == 200 {
		fmt.Printf("anonymous ui: 200 mailhog page %s\n", yes(strings.Contains(body, "<title>MailHog</title>")))
	} else {
		fmt.Printf("anonymous ui: %s\n", refused(status, challenge))
	}
	anon.list("anonymous")
	anon.read("anonymous", id)
	anon.remove("anonymous", id)

	if *control == "" {
		anon.read("anonymous", id)
		anon.list("anonymous")
		return
	}

	p := strings.SplitN(*control, ":", 2)
	if len(p) != 2 {
		fail("--control wants user:password")
	}
	ctl := client{base: anon.base, user: p[0], password: p[1]}
	ctl.list("control")
	ctl.read("control", id)
	ctl.remove("control", id)
	ctl.read("control", id)
	ctl.list("control")
}
