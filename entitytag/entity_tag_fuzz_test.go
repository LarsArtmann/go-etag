package entitytag

import (
	"slices"
	"strings"
	"testing"
)

// asciiWhitespace is the whitespace the element scanner steps over at the
// start of an element: the six ASCII whitespace characters.
const asciiWhitespace = " \t\n\v\f\r"

// FuzzParseETag checks ParseETag against the grammar of RFC 7232 §2.3, written
// out once more in referenceEntityTag, for every input where no documented
// deviation applies: it is the executable form of the theorem `parseETag_iff`
// in spec/lean/ETagSpec/Conformance.lean. It also checks that ParseETag never
// panics and that every parsed tag round-trips.
func FuzzParseETag(f *testing.F) {
	f.Add(`"abc"`)
	f.Add(`W/"abc"`)
	f.Add("abc")
	f.Add("")
	f.Add(`""`)
	f.Add(`"a,b"`)
	f.Add(`"a\"b"`)
	f.Add(`"a"b"`)
	f.Add(`"a b"`)
	f.Add("*")
	f.Add(`  "abc"  `)
	f.Add(" \t\"abc\"\t")
	f.Add(`"W/abc"`)
	f.Add(`W/W/"abc"`)
	f.Add(`w/"abc"`)
	f.Add("\u0085\"0\"")

	f.Fuzz(func(t *testing.T, raw string) {
		tag, ok := ParseETag(raw)

		if !ok {
			if tag.IsValid() {
				t.Fatalf("ParseETag(%q) returned ok=false but tag is valid: %v", raw, tag)
			}
		} else {
			if !tag.IsValid() {
				t.Fatalf("ParseETag(%q) returned ok=true but tag is not valid", raw)
			}

			reparsed, reparseOK := ParseETag(tag.String())
			if !reparseOK {
				t.Fatalf("ParseETag(%q).String() = %q failed to re-parse", raw, tag.String())
			}

			if reparsed != tag {
				t.Fatalf("round-trip mismatch: %v != %v", reparsed, tag)
			}
		}

		assertParseETagMatchesTheGrammar(t, raw, tag, ok)
	})
}

// assertParseETagMatchesTheGrammar holds ParseETag to the RFC grammar wherever
// the two must agree: D5 (whitespace beyond OWS was trimmed) and D2 (an
// interior outside etagc) are the only reasons to differ.
func assertParseETagMatchesTheGrammar(t *testing.T, raw string, tag ETag, ok bool) {
	t.Helper()

	// D5: ParseETag trims with strings.TrimSpace, which strips every Unicode
	// whitespace character, not only SP and HTAB. Where that changes the
	// input, the RFC grammar and ParseETag read two different strings.
	if strings.TrimSpace(raw) != trimOWS(raw) {
		return
	}

	if ok && !allEtagc(tag.OpaqueTag()) {
		return
	}

	want, wantOK := referenceEntityTag(trimOWS(raw))
	if ok != wantOK || (ok && tag != want) {
		t.Fatalf("ParseETag(%q) = %v, %v; the RFC grammar says %v, %v", raw, tag, ok, want, wantOK)
	}
}

// referenceEntityTag is the grammar of RFC 7232 §2.3, written out directly:
// `entity-tag = [ "W/" ] DQUOTE 1*etagc DQUOTE`.
func referenceEntityTag(s string) (ETag, bool) {
	value := s
	strength := Strong

	if strings.HasPrefix(value, "W/") {
		strength = Weak
		value = value[weakPrefixLen:]
	}

	if len(value) < minETagWireLen+1 || value[0] != '"' || value[len(value)-1] != '"' ||
		!allEtagc(value[1:len(value)-1]) {
		return ETag{}, false //nolint:exhaustruct_v5 // zero value signals parse failure
	}

	return ETag{
		opaque:   value[1 : len(value)-1],
		strength: strength,
	}, true
}

// FuzzParseETagList verifies that ParseETagList never panics on arbitrary
// input, always returns a non-nil slice, and every element is a valid ETag
// that round-trips through String().
func FuzzParseETagList(f *testing.F) {
	f.Add(`"abc"`)
	f.Add(`"abc", "def"`)
	f.Add(`"abc", W/"def"`)
	f.Add("*")
	f.Add("")
	f.Add(`"abc",, "def"`)
	f.Add(`"a,b"`)
	f.Add(`"a\"b", "c"`)
	f.Add(`"a\", "b"`)
	f.Add(`"a"x, "b"`)
	f.Add(`"a" "b"`)
	f.Add(`W/"x", "y", W/"z"`)
	f.Add(`"unterminated`)

	f.Fuzz(func(t *testing.T, header string) {
		tags := ParseETagList(header)

		if tags == nil {
			t.Fatalf("ParseETagList(%q) returned nil; expected non-nil slice", header)
		}

		for i, tag := range tags {
			if !tag.IsValid() {
				t.Fatalf("ParseETagList(%q)[%d] is not a valid ETag: %v", header, i, tag)
			}

			reparsed, ok := ParseETag(tag.String())
			if !ok || reparsed != tag {
				t.Fatalf("ParseETagList(%q)[%d] round-trip failed: %v", header, i, tag)
			}
		}
	})
}

// FuzzExtractRawETags checks the element scanner against a second reader that
// was written independently of it, and holds it to its shape property: every
// raw element is `[ "W/" ] DQUOTE ... DQUOTE` without a DQUOTE inside, and the
// elements occur in the input, in order.
func FuzzExtractRawETags(f *testing.F) {
	f.Add(`"a\", "b"`)
	f.Add(`"a"x, "b"`)
	f.Add(`"a" "b"`)
	f.Add(`"a, "b"`)
	f.Add(`"""`)
	f.Add(`W/, "b"`)
	f.Add(`W/x"a", "b"`)
	f.Add(`"unterminated, "b"`)
	f.Add(` "" , W/"a" ,, `)

	f.Fuzz(func(t *testing.T, header string) {
		raws := extractRawETags(header)

		if want := referenceRawETags(header); !slices.Equal(raws, want) {
			t.Fatalf("extractRawETags(%q) = %q; the reference reader says %q", header, raws, want)
		}

		from := 0

		for _, raw := range raws {
			if element, end, ok := readElement(raw); !ok || end != len(raw) || element != raw {
				t.Fatalf("extractRawETags(%q) returned an element that is not [ \"W/\" ] DQUOTE ... DQUOTE: %q",
					header, raw)
			}

			at := strings.Index(header[from:], raw)
			if at < 0 {
				t.Fatalf("extractRawETags(%q) = %q: %q is not a later part of the input", header, raws, raw)
			}

			from += at + len(raw)
		}
	})
}

// referenceRawETags reads the entity-tag-shaped elements of a list value with
// an algorithm written independently of the scanner: at the start of every
// element it checks the element grammar directly, junk jumps to the next
// comma, and behind an element nothing counts until the next comma.
func referenceRawETags(list string) []string {
	var tags []string

	index := 0
	afterElement := false

	for index < len(list) {
		if !afterElement && (isSpaceByte(list[index]) || list[index] == ',') {
			index++

			continue
		}

		if raw, end, ok := readElement(list[index:]); !afterElement && ok {
			tags = append(tags, raw)
			index += end
			afterElement = true

			continue
		}

		comma := strings.IndexByte(list[index:], ',')
		if comma < 0 {
			break
		}

		index += comma + 1
		afterElement = false
	}

	return tags
}

// readElement reports whether s starts with the element `[ "W/" ] DQUOTE ...
// DQUOTE`, and returns that element and the index just behind it.
func readElement(s string) (string, int, bool) {
	body := s

	if strings.HasPrefix(body, "W/") {
		body = body[weakPrefixLen:]
	}

	if body == "" || body[0] != '"' {
		return "", 0, false
	}

	closing := strings.IndexByte(body[1:], '"')
	if closing < 0 {
		return "", 0, false
	}

	end := len(s) - len(body) + closing + minETagWireLen

	return s[:end], end, true
}

// isSpaceByte mirrors the scanner's whitespace, written out again.
func isSpaceByte(c byte) bool {
	return strings.IndexByte(asciiWhitespace, c) >= 0
}
