package main

// smtp-relay: lets the assembly mailer (plain SMTP on loopback) reach a
// server that requires TLS.
//
//	asmvel-tls smtp-relay -upstream smtp.example.com:465 -mode tls
//	asmvel-tls smtp-relay -upstream smtp.example.com:587 -mode starttls
//
// then MAIL_HOST=127.0.0.1 MAIL_PORT=2525 (the relay's -listen address).
//
// In "tls" mode the relay dials with implicit TLS and pipes bytes both ways.
// In "starttls" mode it reads the greeting, sends EHLO and STARTTLS, does
// the handshake, then greets the client itself; the client's own EHLO is
// the required post-STARTTLS EHLO. The upstream certificate is always
// verified (system roots, or -ca for a private CA).

import (
	"bufio"
	"crypto/tls"
	"crypto/x509"
	"errors"
	"flag"
	"fmt"
	"io"
	"log"
	"net"
	"os"
	"strings"
	"time"
)

func smtpRelay(args []string) {
	fs := flag.NewFlagSet("smtp-relay", flag.ExitOnError)
	listen := fs.String("listen", env("SMTP_RELAY_LISTEN", "127.0.0.1:2525"), "plain SMTP listen address (keep it on loopback)")
	upstream := fs.String("upstream", env("SMTP_RELAY_UPSTREAM", ""), "SMTP server host:port")
	mode := fs.String("mode", env("SMTP_RELAY_MODE", ""), "tls (implicit, port 465) or starttls (port 587); default from the port")
	caFile := fs.String("ca", env("SMTP_RELAY_CA", ""), "PEM CA bundle to trust instead of the system roots")
	ehlo := fs.String("ehlo", env("MAIL_EHLO_DOMAIN", "localhost"), "EHLO name used before STARTTLS")
	fs.Parse(args)

	host, port, err := net.SplitHostPort(*upstream)
	if err != nil || host == "" {
		log.Fatalf("smtp-relay: -upstream host:port is required")
	}
	if *mode == "" {
		*mode = "starttls"
		if port == "465" {
			*mode = "tls"
		}
	}
	if *mode != "tls" && *mode != "starttls" {
		log.Fatalf("smtp-relay: -mode must be tls or starttls")
	}
	cfg := &tls.Config{ServerName: host, MinVersion: tls.VersionTLS12}
	if *caFile != "" {
		pem, err := os.ReadFile(*caFile)
		if err != nil {
			log.Fatalf("smtp-relay: %v", err)
		}
		cfg.RootCAs = x509.NewCertPool()
		if !cfg.RootCAs.AppendCertsFromPEM(pem) {
			log.Fatalf("smtp-relay: no certificates in %s", *caFile)
		}
	}

	ln, err := net.Listen("tcp", *listen)
	if err != nil {
		log.Fatalf("smtp-relay: %v", err)
	}
	log.Printf("smtp-relay listening on %s -> %s (%s)", ln.Addr(), *upstream, *mode)
	for {
		c, err := ln.Accept()
		if err != nil {
			log.Fatalf("smtp-relay: %v", err)
		}
		go func() {
			defer c.Close()
			up, err := dialSMTP(*upstream, *mode, *ehlo, cfg)
			if err != nil {
				log.Printf("smtp-relay: %v", err)
				fmt.Fprintf(c, "421 4.4.0 relay cannot reach upstream securely\r\n")
				return
			}
			defer up.Close()
			if *mode == "starttls" {
				fmt.Fprintf(c, "220 %s ESMTP (TLS via asmvel-tls)\r\n", host)
			}
			pipe(c, up)
		}()
	}
}

func dialSMTP(addr, mode, ehlo string, cfg *tls.Config) (net.Conn, error) {
	d := &net.Dialer{Timeout: 15 * time.Second}
	if mode == "tls" {
		return tls.DialWithDialer(d, "tcp", addr, cfg)
	}
	raw, err := d.Dial("tcp", addr)
	if err != nil {
		return nil, err
	}
	raw.SetDeadline(time.Now().Add(30 * time.Second))
	r := bufio.NewReader(raw)
	fail := func(err error) (net.Conn, error) { raw.Close(); return nil, err }
	if _, err := smtpReply(r, "220"); err != nil {
		return fail(err)
	}
	fmt.Fprintf(raw, "EHLO %s\r\n", ehlo)
	caps, err := smtpReply(r, "250")
	if err != nil {
		return fail(err)
	}
	if !strings.Contains(strings.ToUpper(caps), "STARTTLS") {
		return fail(errors.New("upstream does not offer STARTTLS"))
	}
	fmt.Fprintf(raw, "STARTTLS\r\n")
	if _, err := smtpReply(r, "220"); err != nil {
		return fail(err)
	}
	if r.Buffered() > 0 {
		return fail(errors.New("upstream sent data before the TLS handshake")) // STARTTLS injection
	}
	tc := tls.Client(raw, cfg)
	if err := tc.Handshake(); err != nil {
		return fail(err)
	}
	raw.SetDeadline(time.Time{})
	return tc, nil
}

// smtpReply reads a possibly multi-line reply and checks its code.
func smtpReply(r *bufio.Reader, want string) (string, error) {
	var all strings.Builder
	for {
		line, err := r.ReadString('\n')
		if err != nil {
			return "", err
		}
		all.WriteString(line)
		if len(line) < 4 || line[:3] != want {
			return "", fmt.Errorf("upstream replied %q, want %s", strings.TrimSpace(line), want)
		}
		if line[3] != '-' {
			return all.String(), nil
		}
	}
}

func pipe(a, b net.Conn) {
	done := make(chan struct{}, 2)
	cp := func(dst, src net.Conn) {
		io.Copy(dst, src)
		if tc, ok := dst.(*tls.Conn); ok {
			tc.CloseWrite()
		} else if tcp, ok := dst.(*net.TCPConn); ok {
			tcp.CloseWrite()
		}
		done <- struct{}{}
	}
	go cp(a, b)
	go cp(b, a)
	<-done
	<-done
}
