package entitytag

import (
	"slices"
	"testing"
)

func TestParseETag(t *testing.T) {
	t.Parallel()

	tests := []struct {
		name       string
		input      string
		wantOk     bool
		wantOpaque string
		wantWeak   bool
	}{
		{name: "strong tag", input: `"abc"`, wantOk: true, wantOpaque: "abc", wantWeak: false},
		{name: "weak tag", input: `W/"abc"`, wantOk: true, wantOpaque: "abc", wantWeak: true},
		{name: "with whitespace", input: `  "abc"  `, wantOk: true, wantOpaque: "abc", wantWeak: false},
		{name: "no quotes", input: `abc`, wantOk: false},
		{name: "empty quotes", input: `""`, wantOk: false},
		{name: "only opening quote", input: `"abc`, wantOk: false},
		{name: "only closing quote", input: `abc"`, wantOk: false},
		{name: "empty string", input: ``, wantOk: false},
		{name: "W/ only", input: `W/`, wantOk: false},
		// RFC 7232 §2.3: weak = %x57.2F ; "W/", case-sensitive.
		{name: "lowercase weak prefix", input: `w/"abc"`, wantOk: false},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			t.Parallel()

			tag, ok := ParseETag(tt.input)
			if ok != tt.wantOk {
				t.Fatalf("ParseETag(%q) ok = %v, want %v", tt.input, ok, tt.wantOk)
			}

			if !ok {
				return
			}

			if tag.OpaqueTag() != tt.wantOpaque {
				t.Errorf("opaque = %q, want %q", tag.OpaqueTag(), tt.wantOpaque)
			}

			if tag.IsWeak() != tt.wantWeak {
				t.Errorf("weak = %v, want %v", tag.IsWeak(), tt.wantWeak)
			}
		})
	}
}

func TestParseETagList(t *testing.T) {
	t.Parallel()

	tags := ParseETagList(`"a,b", W/"c", "d"`)
	if len(tags) != 3 {
		t.Fatalf("len(tags) = %d, want 3", len(tags))
	}

	if tags[0].OpaqueTag() != "a,b" {
		t.Errorf("tags[0] opaque = %q, want %q", tags[0].OpaqueTag(), "a,b")
	}

	if !tags[1].IsWeak() {
		t.Error("tags[1] should be weak")
	}

	if tags[1].OpaqueTag() != "c" {
		t.Errorf("tags[1] opaque = %q, want %q", tags[1].OpaqueTag(), "c")
	}

	if tags[2].OpaqueTag() != "d" {
		t.Errorf("tags[2] opaque = %q, want %q", tags[2].OpaqueTag(), "d")
	}
}

func TestParseETagList_SkipsMalformed(t *testing.T) {
	t.Parallel()

	tags := ParseETagList(`"valid", not-a-tag, "also-valid"`)
	if len(tags) != 2 {
		t.Fatalf("len(tags) = %d, want 2 (malformed tag skipped)", len(tags))
	}
}

func TestParseETagList_Empty(t *testing.T) {
	t.Parallel()

	tags := ParseETagList("")
	if len(tags) != 0 {
		t.Errorf("len(tags) = %d, want 0", len(tags))
	}
}

func TestExtractRawETags_BackslashIsData(t *testing.T) {
	t.Parallel()

	// RFC 7232 Appendix A removed quoted-string escaping from the entity-tag
	// ABNF, so a backslash is an ordinary etagc and the DQUOTE after it closes
	// the tag. Until 2026-12-12 the splitter honoured `\"` as an escape and
	// read the first two lists as a single tag.
	tests := []struct {
		name  string
		input string
		want  []string
	}{
		{name: "backslash before the closing quote", input: `"a\", "b"`, want: []string{`"a\"`, `"b"`}},
		{name: "backslash inside the tag", input: `"a\"b", "c"`, want: []string{`"a\"`, `"c"`}},
		{name: "weak tag ending in a backslash", input: `W/"a\"b", "c"`, want: []string{`W/"a\"`, `"c"`}},
		{name: "backslash in both tags", input: `"\a", "b\"`, want: []string{`"\a"`, `"b\"`}},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			t.Parallel()

			if got := extractRawETags(tt.input); !slices.Equal(got, tt.want) {
				t.Errorf("extractRawETags(%q) = %q, want %q", tt.input, got, tt.want)
			}
		})
	}
}

func TestParseETagList_BackslashIsData(t *testing.T) {
	t.Parallel()

	// Before 2026-12-12 this list parsed as one tag with the opaque value
	// `a\, "b`, so neither `a\` nor `b` matched and the middleware sent a 200
	// instead of a 304.
	want := []ETag{NewETag(`a\`, Strong), NewETag("b", Strong)}

	tags := ParseETagList(`"a\", "b"`)
	if !slices.Equal(tags, want) {
		t.Errorf("ParseETagList = %v, want %v", tags, want)
	}
}

func TestExtractRawETags(t *testing.T) {
	t.Parallel()

	tests := []struct {
		name  string
		input string
		want  []string
	}{
		{name: "trailing comma", input: `"a", "b",`, want: []string{`"a"`, `"b"`}},
		{name: "leading comma", input: `, "a", "b"`, want: []string{`"a"`, `"b"`}},
		{name: "empty entries", input: `"a",, "b"`, want: []string{`"a"`, `"b"`}},
		{name: "whitespace between commas", input: `"a",   , "b"`, want: []string{`"a"`, `"b"`}},
		{name: "single tag no comma", input: `"only"`, want: []string{`"only"`}},
		{name: "only commas", input: `,,,`},
		{name: "only whitespace", input: "   \t\n"},
		{name: "comma in opaque tag", input: `"a,b,c"`, want: []string{`"a,b,c"`}},
		{name: "junk element", input: `not-a-tag, "b"`, want: []string{`"b"`}},
		{name: "junk with quotes", input: `"a"x"y", "b"`, want: []string{`"a"`, `"b"`}},
		{name: "quote inside junk", input: `x"a", "b"`, want: []string{`"b"`}},
		{name: "missing comma", input: `"a" "b"`, want: []string{`"a"`}},
		{name: "quote after element", input: `"a"b", "c"`, want: []string{`"a"`, `"c"`}},
		{name: "weak tag with junk", input: `W/"a"x, "b"`, want: []string{`W/"a"`, `"b"`}},
		{name: "unterminated second element", input: `"a", "b`, want: []string{`"a"`}},
		{name: "first closing quote wins", input: `"a, "b"`, want: []string{`"a, "`}},
		{name: "unterminated weak element", input: `W/"a`},
		{name: "lowercase weakness indicator", input: `w/"a", "b"`, want: []string{`"b"`}},
		{name: "space inside weakness indicator", input: `W /"a", "b"`, want: []string{`"b"`}},
		{name: "missing slash", input: `W"a", "b"`, want: []string{`"b"`}},
		{name: "double slash", input: `W//"a", "b"`, want: []string{`"b"`}},
		{name: "lone weakness indicator", input: `W`},
		{name: "weakness prefix only", input: `W/`},
		{name: "empty tag element", input: `""`, want: []string{`""`}},
		{name: "line feed and tab as whitespace", input: "\n\t\"a\"\n,\t\"b\"", want: []string{`"a"`, `"b"`}},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			t.Parallel()

			if got := extractRawETags(tt.input); !slices.Equal(got, tt.want) {
				t.Errorf("extractRawETags(%q) = %q, want %q", tt.input, got, tt.want)
			}
		})
	}
}

func TestParseETagList_AllMalformed(t *testing.T) {
	t.Parallel()

	tags := ParseETagList("garbage, also-not-a-tag, 12345")
	if tags == nil {
		t.Fatal("ParseETagList returned nil for all-malformed input")
	}

	if len(tags) != 0 {
		t.Errorf("len(tags) = %d, want 0 for all-malformed input", len(tags))
	}
}

func TestParseETagList_WhitespaceOnly(t *testing.T) {
	t.Parallel()

	tags := ParseETagList("   ")
	if tags == nil {
		t.Fatal("ParseETagList returned nil for whitespace-only input")
	}

	if len(tags) != 0 {
		t.Errorf("len(tags) = %d, want 0", len(tags))
	}
}
