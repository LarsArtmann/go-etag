package entitytag

import (
	"slices"
	"strings"
	"testing"
)

// Row-by-row replay of the conformance corpus against the real Go code.
// conformance_test.go loads the corpus and says what it is.
//
// The first test checks that the Go code equals its Lean transcription on
// every row. The other four check that it relates to the RFC model exactly as
// docs/rfc7232-conformance.md documents: every disagreement must be one of
// the documented deviations D2 to D5.

func TestConformance_GoMatchesItsLeanModel(t *testing.T) {
	t.Parallel()

	rows := loadConformanceCorpus(t)
	failures := conformanceFailures{t: t}

	for _, row := range rows {
		tag, ok := ParseETag(row.input)
		if got := encodeSingle(tag, ok); got != row.goSingle {
			failures.add(row, "ParseETag = "+got+", Go model says "+row.goSingle)
		}

		if got := encodeTags(ParseETagList(row.input)); got != row.goField {
			failures.add(row, "ParseETagList = "+got+", Go model says "+row.goField)
		}

		if got := semBits(row.input); got != row.goSem {
			failures.add(row, "match verdicts = "+got+", Go model says "+row.goSem)
		}
	}

	failures.report(len(rows))
}

func TestConformance_ParseETagDeviatesOnlyAsDocumented(t *testing.T) {
	t.Parallel()

	rows := loadConformanceCorpus(t)
	failures := conformanceFailures{t: t}

	for _, row := range rows {
		tag, ok := ParseETag(row.input)

		switch {
		case row.spec.hasSingle && !row.spec.single.isEmpty():
			if !ok || tag != row.spec.single.etag() {
				failures.add(
					row,
					"ParseETag = "+encodeSingle(tag, ok)+", RFC tag is "+encodeTag(row.spec.single.etag()),
				)
			}
		case row.spec.hasSingle:
			// D3: the RFC-valid empty tag is rejected, because the zero ETag means "no tag".
			if ok {
				failures.add(row, "ParseETag accepted the empty tag the Go model rejects")
			}
		case ok && allEtagc(tag.OpaqueTag()) && strings.TrimSpace(row.input) == trimOWS(row.input):
			// D2: an interior outside etagc. D5: whitespace beyond OWS was trimmed. Nothing else
			// lets Go accept a tag the RFC rejects.
			failures.add(row, "ParseETag = "+encodeSingle(tag, ok)+", RFC rejects, and neither D2 nor D5 explains it")
		}
	}

	failures.report(len(rows))
}

func TestConformance_ParseETagListDeviatesOnlyAsDocumented(t *testing.T) {
	t.Parallel()

	rows := loadConformanceCorpus(t)
	failures := conformanceFailures{t: t}

	for _, row := range rows {
		got := ParseETagList(row.input)

		switch {
		case row.spec.wildcard:
			if len(got) != 0 {
				failures.add(row, "ParseETagList = "+encodeTags(got)+", the wildcard yields no tags")
			}
		case row.spec.malformed:
			// D4: a malformed value is salvaged element by element; whatever it yields is pinned by
			// TestConformance_GoMatchesItsLeanModel.
		default:
			want := make([]ETag, 0, len(row.spec.tags))
			for _, tag := range row.spec.tags {
				if !tag.isEmpty() {
					want = append(want, tag.etag())
				}
			}

			if !slices.Equal(got, want) {
				failures.add(row, "ParseETagList = "+encodeTags(got)+", RFC list without empty tags is "+
					encodeTags(want))
			}
		}
	}

	failures.report(len(rows))
}

func TestConformance_MatchesIfNoneMatchDeviatesOnlyAsDocumented(t *testing.T) {
	t.Parallel()

	rows := loadConformanceCorpus(t)
	failures := conformanceFailures{t: t}

	for _, row := range rows {
		got := semBits(row.input)

		switch {
		case row.spec.wildcard:
			if got != strings.Repeat("1", verdictCount) {
				failures.add(row, "match verdicts = "+got+", the wildcard matches everything")
			}
		case row.spec.malformed:
			// D4: the lenient read may report a match where RFC 9110 §13.1.2 step 3 says the
			// condition is true. The Go model pins the exact verdicts.
		default:
			if got[:verdictMatchStrong] != row.specSem[:verdictMatchStrong] {
				failures.add(row, "If-None-Match verdicts = "+got[:verdictMatchStrong]+", RFC says "+
					row.specSem[:verdictMatchStrong])
			}
		}
	}

	failures.report(len(rows))
}

func TestConformance_MatchesIfMatchAgreesWithTheRFC(t *testing.T) {
	t.Parallel()

	rows := loadConformanceCorpus(t)
	failures := conformanceFailures{t: t}

	for _, row := range rows {
		if got := semBits(row.input); got[verdictMatchStrong:] != row.specSem[verdictMatchStrong:] {
			failures.add(row, "If-Match verdicts = "+got[verdictMatchStrong:]+", RFC says "+
				row.specSem[verdictMatchStrong:])
		}
	}

	failures.report(len(rows))
}
