package updating

import (
	"context"
	"crypto/tls"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"time"
)

const (
	largestFeed     = 4 << 20
	largestDownload = 512 << 20
	downloadsWithin = 10 * time.Minute
)

var errNotHTTPS = errors.New("updates only come over HTTPS")

// secureTransport takes nothing older than TLS 1.3, as everything the runner does on a network.
func secureTransport() http.RoundTripper {
	return &http.Transport{
		Proxy:               http.ProxyFromEnvironment,
		TLSClientConfig:     &tls.Config{MinVersion: tls.VersionTLS13},
		TLSHandshakeTimeout: 30 * time.Second,
		ForceAttemptHTTP2:   true,
	}
}

// get reads what's at address, and refuses more than limit bytes. GitHub redirects its downloads.
func get(ctx context.Context, transport http.RoundTripper, address string, limit int64) ([]byte, error) {
	parsed, err := url.Parse(address)
	if err != nil || parsed.Scheme != "https" {
		return nil, errNotHTTPS
	}
	ctx, cancel := context.WithTimeout(ctx, downloadsWithin)
	defer cancel()
	request, err := http.NewRequestWithContext(ctx, http.MethodGet, address, nil)
	if err != nil {
		return nil, err //nolint:wrapcheck // The caller says what it was for.
	}
	client := http.Client{Transport: transport, CheckRedirect: func(next *http.Request, before []*http.Request) error {
		if next.URL.Scheme != "https" {
			return errNotHTTPS
		}
		if len(before) >= 10 {
			return errors.New("too many redirects")
		}
		return nil
	}}
	response, err := client.Do(request)
	if err != nil {
		return nil, err //nolint:wrapcheck // The same.
	}
	defer func() { _ = response.Body.Close() }()
	if response.StatusCode != http.StatusOK {
		return nil, fmt.Errorf("the server answered %s", response.Status)
	}
	data, err := io.ReadAll(io.LimitReader(response.Body, limit+1))
	if err != nil {
		return nil, err //nolint:wrapcheck // The same.
	}
	if int64(len(data)) > limit {
		return nil, errors.New("it's larger than it should be")
	}
	return data, nil
}
