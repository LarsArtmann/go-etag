package entitytag

import (
	"slices"
	"strings"
	"testing"
)

// The deviation profile: how often the Go parser deviates from the RFC model
// on the conformance corpus, counted by class. conformance_test.go loads the
// corpus; conformance_replay_test.go holds the row-by-row assertions.

// conformanceProfile counts how the Go parser deviates from the RFC model on
// the corpus. Every count but the last two is a documented deviation.
type conformanceProfile struct {
	rows       int
	exhaustive int
	structured int
	targeted   int
	wildcard   int
	wellFormed int
	malformed  int

	singleAgrees      int
	emptyTagRejected  int // D3: ParseETag rejects the RFC's `""` and `W/""`
	emptyTagDropped   int // D3: ParseETagList drops `""` from a well-formed list
	interiorOutside   int // D2: an opaque-tag interior outside etagc
	trimmedBeyondOWS  int // D5: whitespace beyond OWS was trimmed
	salvagedFromJunk  int // D4: a malformed value that still yielded tags
	noneMatchOnJunk   int // D4: a malformed value where If-None-Match contradicts the RFC
	unexplainedSingle int
	ifMatchDisagrees  int
}

// profileConformance classifies every corpus row. The classification is the
// one docs/rfc7232-conformance.md describes.
func profileConformance(rows []conformanceRow) conformanceProfile {
	profile := conformanceProfile{rows: len(rows)}

	for _, row := range rows {
		switch row.kind {
		case 'E':
			profile.exhaustive++
		case 'L':
			profile.structured++
		case 'T':
			profile.targeted++
		}

		switch {
		case row.spec.wildcard:
			profile.wildcard++
		case row.spec.malformed:
			profile.malformed++

			if row.goField != "0" {
				profile.salvagedFromJunk++
			}

			if row.goSem[:verdictMatchStrong] != row.specSem[:verdictMatchStrong] {
				profile.noneMatchOnJunk++
			}
		default:
			profile.wellFormed++

			if slices.ContainsFunc(row.spec.tags, specTag.isEmpty) {
				profile.emptyTagDropped++
			}
		}

		tag, ok := ParseETag(row.input)

		switch {
		case row.spec.hasSingle && !row.spec.single.isEmpty():
			profile.singleAgrees++
		case row.spec.hasSingle:
			profile.emptyTagRejected++
		case !ok:
			// Both models reject the value.
		case !allEtagc(tag.OpaqueTag()):
			profile.interiorOutside++
		case strings.TrimSpace(row.input) != trimOWS(row.input):
			profile.trimmedBeyondOWS++
		default:
			profile.unexplainedSingle++
		}

		if row.goSem[verdictMatchStrong:] != row.specSem[verdictMatchStrong:] {
			profile.ifMatchDisagrees++
		}
	}

	return profile
}

func TestConformance_DeviationProfile(t *testing.T) {
	t.Parallel()

	rows := loadConformanceCorpus(t)
	got := profileConformance(rows)

	// Regenerate the corpus (scripts/check-lean-oracle.sh does) before updating these numbers,
	// and describe the change in docs/rfc7232-conformance.md.
	want := conformanceProfile{
		rows: 10489, exhaustive: 7381, structured: 3053, targeted: 55,
		wildcard: 50, wellFormed: 1323, malformed: 9116,
		singleAgrees: 80, emptyTagRejected: 21, emptyTagDropped: 582,
		interiorOutside: 2287, trimmedBeyondOWS: 3,
		salvagedFromJunk: 1864, noneMatchOnJunk: 1209,
		unexplainedSingle: 0, ifMatchDisagrees: 0,
	}

	if got != want {
		t.Errorf("deviation profile changed:\n got %+v\nwant %+v", got, want)
	}
}
