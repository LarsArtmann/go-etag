package entitytag

import "testing"

// The sinks keep the compiler from discarding a result it can prove unused.
var (
	benchmarkTagSink  ETag
	benchmarkListSink []ETag
)

func BenchmarkParseETag(b *testing.B) {
	for b.Loop() {
		benchmarkTagSink, _ = ParseETag(`W/"abc123"`)
	}
}

func BenchmarkParseETagList(b *testing.B) {
	for b.Loop() {
		benchmarkListSink = ParseETagList(`"abc123", W/"def456", "779a65e7023cd2e7"`)
	}
}
