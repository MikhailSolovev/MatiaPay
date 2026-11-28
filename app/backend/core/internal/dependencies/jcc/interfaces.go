package jcc

import "net/http"

// ExternalClient is the HTTP client the JCC gateway is called with. Tests of the whole service
// replace it, and nothing closer to our own code, with a mock.
type ExternalClient interface {
	Do(*http.Request) (*http.Response, error)
}
