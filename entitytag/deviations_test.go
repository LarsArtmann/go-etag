package entitytag

import (
	"slices"
	"testing"
)

// The tests in this file pin the documented deviations from RFC 7232 §2.3 and
// RFC 9110 §13.1, so that changing one of them is a visible decision.
// docs/rfc7232-conformance.md describes them; spec/lean holds the
// machine-checked reference.

func TestDeviationD2_OpaqueInteriorIsNotChecked(t *testing.T) {
	t.Parallel()

	// RFC 7232 §2.3: opaque-tag = DQUOTE *etagc DQUOTE, where etagc is every
	// VCHAR except DQUOTE, plus obs-text. ParseETag accepts any interior.
	for _, input := range []string{`"a b"`, "\"a\tb\"", "\"a\x7fb\"", `"a"b"`} {
		tag, ok := ParseETag(input)
		if !ok || tag.OpaqueTag() != input[1:len(input)-1] {
			t.Errorf("ParseETag(%q) = %v, %v; deviation D2 accepts it and keeps its interior", input, tag, ok)
		}
	}

	// A list never yields a tag with a DQUOTE inside: the scanner closes the
	// element at the first DQUOTE.
	for _, tag := range ParseETagList(`"a"b", "c"`) {
		if slices.Contains([]byte(tag.OpaqueTag()), '"') {
			t.Errorf("ParseETagList returned a tag with a DQUOTE inside: %q", tag.OpaqueTag())
		}
	}
}

func TestDeviationD3_EmptyEntityTagIsRejected(t *testing.T) {
	t.Parallel()

	// RFC 7232 §2.3 lists `ETag: ""` as an example, so `""` and `W/""` are
	// entity-tags. Go rejects both, because the zero ETag means "no tag".
	for _, input := range []string{`""`, `W/""`} {
		if tag, ok := ParseETag(input); ok {
			t.Errorf("ParseETag(%q) = %v, true; deviation D3 rejects the empty tag", input, tag)
		}
	}

	want := []ETag{NewETag("a", Strong)}
	if got := ParseETagList(`"", "a", W/""`); !slices.Equal(got, want) {
		t.Errorf("ParseETagList = %v, want %v: deviation D3 drops the empty tag", got, want)
	}
}

func TestDeviationD4_MalformedListIsSalvaged(t *testing.T) {
	t.Parallel()

	// RFC 9110 §13.1.2 step 3: for a value that is not a list of entity-tags
	// the If-None-Match condition is true, so the method is performed. The
	// lenient read keeps the entity-tag-shaped elements of such a value.
	first := []ETag{NewETag("a", Strong)}
	both := []ETag{NewETag("a", Strong), NewETag("b", Strong)}

	tests := []struct {
		header string
		want   []ETag
	}{
		{header: `"a"x, "b"`, want: both},
		{header: `"a", "b`, want: first},
		{header: `"a" "b"`, want: first},
	}

	for _, tt := range tests {
		t.Run(tt.header, func(t *testing.T) {
			t.Parallel()

			if got := ParseETagList(tt.header); !slices.Equal(got, tt.want) {
				t.Errorf("ParseETagList(%q) = %v, want %v", tt.header, got, tt.want)
			}
		})
	}

	if !MatchesIfNoneMatch(NewETag("a", Strong), `"a"x`) {
		t.Error(`MatchesIfNoneMatch("a"x) = false; deviation D4 reports the match the lenient read finds`)
	}
}

func TestDeviationD5_TrimsMoreThanOWS(t *testing.T) {
	t.Parallel()

	// RFC 9110 §5.6.3: OWS = *( SP / HTAB ). strings.TrimSpace also strips
	// the other ASCII whitespace characters, so a vertical tab around a tag
	// does not stop ParseETag.
	for _, whitespace := range []string{"\v", "\f", "\n", "\r"} {
		input := whitespace + `"a"` + whitespace

		tag, ok := ParseETag(input)
		if !ok || tag.OpaqueTag() != "a" {
			t.Errorf("ParseETag(%q) = %v, %v; deviation D5 accepts it", input, tag, ok)
		}
	}
}

func TestMatchesIfMatch_FailsClosedOnMalformedValue(t *testing.T) {
	t.Parallel()

	// RFC 9110 §13.1.1 step 3: "Otherwise, the condition is false." A value
	// that is neither "*" nor a list of entity-tags never matches, not even
	// where the lenient If-None-Match read finds the tag.
	tag := NewETag("a", Strong)

	malformed := []string{`"a"x, "b"`, `"a" "b"`, `a`, `"a", *`, `""`, "\v\"a\"\v", `"a b"`}
	for _, header := range malformed {
		if MatchesIfMatch(tag, header) {
			t.Errorf("MatchesIfMatch(%q) = true; a malformed value never matches", header)
		}
	}

	if MatchesIfMatch(NewETag("a b", Strong), `"a b"`) {
		t.Error(`MatchesIfMatch accepted "a b"; SP is not an etagc, so the value is malformed`)
	}

	// RFC 9110 §5.6.1.2: a recipient must parse and ignore empty list
	// elements, so these values are lists of entity-tags.
	wellFormed := []string{`"a"`, " \t\"a\"\t", `"b",,"a",`}
	for _, header := range wellFormed {
		if !MatchesIfMatch(tag, header) {
			t.Errorf("MatchesIfMatch(%q) = false; the value lists \"a\"", header)
		}
	}
}
