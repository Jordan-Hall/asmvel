// asmvel-tls: a small TLS-terminating reverse proxy for the Asmvel server.
//
// The assembly server speaks plain HTTP/1.1 on loopback. This process adds
// TLS 1.2/1.3, HTTP/2, forwarding headers and request-body buffering (the
// assembly server only accepts Content-Length bodies, not chunked ones),
// gzip for text assets, and keep-alive connections to the upstream.
//
// `asmvel-tls smtp-relay ...` runs the SMTP TLS relay instead (smtp.go).
package main

import (
	"bytes"
	"compress/gzip"
	"context"
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/rand"
	"crypto/sha256"
	"crypto/tls"
	"crypto/x509"
	"crypto/x509/pkix"
	"errors"
	"flag"
	"io"
	"log"
	"math/big"
	"net"
	"net/http"
	"net/http/httputil"
	"net/url"
	"os"
	"os/signal"
	"strconv"
	"strings"
	"syscall"
	"time"
)

// maxBody matches body_limit in framework/http.s: MAX_BODY_SIZE, default
// 8 MiB, capped at the server's 64 MiB buffer.
var maxBody = envInt("MAX_BODY_SIZE", 8<<20, 64<<20)

func envInt(key string, def, max int64) int64 {
	n, err := strconv.ParseInt(os.Getenv(key), 10, 64)
	if err != nil || n <= 0 {
		return def
	}
	return min(n, max)
}

func env(key, def string) string {
	if v := os.Getenv(key); v != "" {
		return v
	}
	return def
}

func main() {
	if len(os.Args) > 1 && os.Args[1] == "smtp-relay" {
		smtpRelay(os.Args[2:])
		return
	}
	listen := flag.String("listen", env("TLS_LISTEN", "127.0.0.1:8443"), "HTTPS listen address")
	upstream := flag.String("upstream", env("TLS_UPSTREAM", "http://127.0.0.1:"+env("APP_PORT", "8000")), "Asmvel server URL")
	certFile := flag.String("cert", env("TLS_CERT", ""), "PEM certificate (self-signed if empty)")
	keyFile := flag.String("key", env("TLS_KEY", ""), "PEM private key")
	redirect := flag.String("redirect", env("TLS_REDIRECT", ""), "optional HTTP listen address that redirects to HTTPS")
	hsts := flag.Bool("hsts", env("TLS_HSTS", "") == "1", "send Strict-Transport-Security (defaults on with a real certificate)")
	gz := flag.String("gzip", env("TLS_GZIP", "assets"), "assets (CSS/JS/SVG/text), all (also HTML/JSON; see BREACH) or off")
	flag.Parse()

	target, err := url.Parse(*upstream)
	if err != nil || target.Scheme != "http" || target.Host == "" {
		log.Fatalf("invalid -upstream %q", *upstream)
	}

	var cert tls.Certificate
	if *certFile != "" {
		if cert, err = tls.LoadX509KeyPair(*certFile, *keyFile); err != nil {
			log.Fatalf("load certificate: %v", err)
		}
		*hsts = *hsts || env("TLS_HSTS", "") != "0"
	} else {
		if cert, err = selfSigned(); err != nil {
			log.Fatalf("generate certificate: %v", err)
		}
		sum := sha256.Sum256(cert.Certificate[0])
		log.Printf("using an in-memory self-signed certificate (sha256 %x)", sum[:8])
	}

	proxy := &httputil.ReverseProxy{
		// Rewrite (unlike Director) drops client-supplied X-Forwarded-* first,
		// so they cannot be spoofed.
		Rewrite: func(pr *httputil.ProxyRequest) {
			pr.SetURL(target)
			pr.SetXForwarded()
			pr.Out.Host = pr.In.Host
		},
		Transport: &http.Transport{
			Proxy:                 nil,
			DialContext:           (&net.Dialer{Timeout: 5 * time.Second}).DialContext,
			ResponseHeaderTimeout: 60 * time.Second,
			// The server keeps a connection open for KEEPALIVE_TIMEOUT seconds
			// (default 5); drop idle ones a second earlier so a request never
			// races the server's close.
			MaxIdleConnsPerHost: 16,
			IdleConnTimeout:     time.Duration(max(envInt("KEEPALIVE_TIMEOUT", 5, 3600)-1, 1)) * time.Second,
			DisableCompression:  true,
		},
		ModifyResponse: func(r *http.Response) error {
			if *hsts {
				r.Header.Set("Strict-Transport-Security", "max-age=31536000; includeSubDomains")
			}
			return compress(r, *gz)
		},
		ErrorHandler: func(w http.ResponseWriter, r *http.Request, err error) {
			log.Printf("upstream error: %s %s: %v", r.Method, r.URL.Path, err)
			http.Error(w, "502 Bad Gateway", http.StatusBadGateway)
		},
	}

	handler := http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		start := time.Now()
		if err := bufferBody(w, r); err != nil {
			return
		}
		proxy.ServeHTTP(w, r)
		log.Printf("%s %s %s %s (%s)", r.RemoteAddr, r.Proto, r.Method, r.URL.RequestURI(), time.Since(start).Round(time.Microsecond))
	})

	srv := &http.Server{
		Addr:              *listen,
		Handler:           handler,
		ReadHeaderTimeout: 10 * time.Second,
		ReadTimeout:       30 * time.Second,
		WriteTimeout:      90 * time.Second,
		IdleTimeout:       120 * time.Second,
		MaxHeaderBytes:    32 << 10, // matches HDR_CAP
		TLSConfig: &tls.Config{
			MinVersion:   tls.VersionTLS12,
			Certificates: []tls.Certificate{cert},
			NextProtos:   []string{"h2", "http/1.1"},
		},
		ErrorLog: log.New(io.Discard, "", 0), // silence TLS handshake noise
	}

	var redir *http.Server
	if *redirect != "" {
		_, httpsPort, _ := net.SplitHostPort(*listen)
		redir = &http.Server{
			Addr:              *redirect,
			ReadHeaderTimeout: 5 * time.Second,
			Handler: http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
				host, _, err := net.SplitHostPort(r.Host)
				if err != nil {
					host = r.Host
				}
				if httpsPort != "443" {
					host = net.JoinHostPort(host, httpsPort)
				}
				http.Redirect(w, r, "https://"+host+r.URL.RequestURI(), http.StatusMovedPermanently)
			}),
		}
		go func() {
			if err := redir.ListenAndServe(); err != nil && !errors.Is(err, http.ErrServerClosed) {
				log.Fatalf("redirect listener: %v", err)
			}
		}()
		log.Printf("redirecting http://%s -> https", *redirect)
	}

	go func() {
		log.Printf("asmvel-tls listening on https://%s -> %s", *listen, target)
		if err := srv.ListenAndServeTLS("", ""); err != nil && !errors.Is(err, http.ErrServerClosed) {
			log.Fatalf("listen: %v", err)
		}
	}()

	stop := make(chan os.Signal, 1)
	signal.Notify(stop, syscall.SIGINT, syscall.SIGTERM)
	<-stop
	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()
	_ = srv.Shutdown(ctx)
	if redir != nil {
		_ = redir.Shutdown(ctx)
	}
}

// compress gzips a response the client accepts. By default only assets:
// compressing pages that mix secrets (CSRF tokens) with reflected input
// enables BREACH, so HTML and JSON need -gzip all.
func compress(r *http.Response, mode string) error {
	if mode == "off" || r.Request.Method == http.MethodHead || r.StatusCode < 200 || r.StatusCode == 204 ||
		r.StatusCode == 206 || r.StatusCode == 304 || r.Header.Get("Content-Encoding") != "" ||
		strings.Contains(r.Header.Get("Cache-Control"), "no-transform") || !acceptsGzip(r.Request.Header.Get("Accept-Encoding")) {
		return nil
	}
	ct := strings.ToLower(r.Header.Get("Content-Type"))
	ok := strings.HasPrefix(ct, "text/css") || strings.Contains(ct, "javascript") || strings.HasPrefix(ct, "image/svg+xml") ||
		strings.HasPrefix(ct, "text/plain") || strings.HasPrefix(ct, "application/xml") || strings.HasPrefix(ct, "font/ttf")
	if mode == "all" {
		ok = ok || strings.HasPrefix(ct, "text/html") || strings.HasPrefix(ct, "application/json")
	}
	if !ok {
		return nil
	}
	body, err := io.ReadAll(io.LimitReader(r.Body, 64<<20))
	r.Body.Close()
	if err != nil {
		return err
	}
	r.Header.Add("Vary", "Accept-Encoding")
	if len(body) < 1024 { // not worth it
		r.Body = io.NopCloser(bytes.NewReader(body))
		return nil
	}
	var buf bytes.Buffer
	zw, _ := gzip.NewWriterLevel(&buf, gzip.DefaultCompression)
	zw.Write(body)
	zw.Close()
	r.Body = io.NopCloser(&buf)
	r.ContentLength = int64(buf.Len())
	r.Header.Set("Content-Length", strconv.Itoa(buf.Len()))
	r.Header.Set("Content-Encoding", "gzip")
	if etag := r.Header.Get("ETag"); strings.HasPrefix(etag, `"`) {
		r.Header.Set("ETag", `W/`+etag) // the bytes differ from the identity ETag
	}
	return nil
}

func acceptsGzip(ae string) bool {
	for _, part := range strings.Split(ae, ",") {
		name, params, _ := strings.Cut(strings.TrimSpace(part), ";")
		if strings.EqualFold(strings.TrimSpace(name), "gzip") || strings.TrimSpace(name) == "*" {
			q := strings.ReplaceAll(strings.TrimSpace(params), " ", "")
			return q != "q=0" && q != "q=0.0" && q != "q=0.00" && q != "q=0.000"
		}
	}
	return false
}

// bufferBody reads a body of unknown length (HTTP/2 or chunked) so the
// upstream request carries a Content-Length.
func bufferBody(w http.ResponseWriter, r *http.Request) error {
	if r.ContentLength > maxBody {
		http.Error(w, "413 Content Too Large", http.StatusRequestEntityTooLarge)
		return errors.New("too large")
	}
	if r.ContentLength >= 0 {
		if r.ContentLength == 0 {
			r.Body = http.NoBody
		}
		return nil
	}
	data, err := io.ReadAll(http.MaxBytesReader(w, r.Body, maxBody))
	if err != nil {
		var tooBig *http.MaxBytesError
		if errors.As(err, &tooBig) {
			http.Error(w, "413 Content Too Large", http.StatusRequestEntityTooLarge)
		} else {
			http.Error(w, "400 Bad Request", http.StatusBadRequest)
		}
		return err
	}
	r.ContentLength = int64(len(data))
	r.TransferEncoding = nil
	r.Body = io.NopCloser(bytes.NewReader(data))
	if len(data) == 0 {
		r.Body = http.NoBody
	}
	return nil
}

func selfSigned() (tls.Certificate, error) {
	key, err := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	if err != nil {
		return tls.Certificate{}, err
	}
	serial, err := rand.Int(rand.Reader, new(big.Int).Lsh(big.NewInt(1), 127))
	if err != nil {
		return tls.Certificate{}, err
	}
	host, _ := os.Hostname()
	names := []string{"localhost"}
	if host != "" && !strings.Contains(host, " ") {
		names = append(names, host)
	}
	tmpl := &x509.Certificate{
		SerialNumber:          serial,
		Subject:               pkix.Name{CommonName: "asmvel local development"},
		NotBefore:             time.Now().Add(-time.Hour),
		NotAfter:              time.Now().Add(30 * 24 * time.Hour),
		KeyUsage:              x509.KeyUsageDigitalSignature,
		ExtKeyUsage:           []x509.ExtKeyUsage{x509.ExtKeyUsageServerAuth},
		BasicConstraintsValid: true,
		DNSNames:              names,
		IPAddresses:           []net.IP{net.ParseIP("127.0.0.1"), net.ParseIP("::1")},
	}
	der, err := x509.CreateCertificate(rand.Reader, tmpl, tmpl, &key.PublicKey, key)
	if err != nil {
		return tls.Certificate{}, err
	}
	return tls.Certificate{Certificate: [][]byte{der}, PrivateKey: key}, nil
}

func init() {
	log.SetFlags(log.LstdFlags)
	log.SetPrefix("[tls] ")
}
