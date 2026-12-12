package entitytag

import (
	"slices"
	"strings"
)

// ParseETagList returns every entity-tag it can find in a comma-separated
// If-Match or If-None-Match header value, in order.
//
// The list is read leniently. An element is kept when it is shaped like an
// entity-tag, `[ "W/" ] DQUOTE ... DQUOTE`, and [ParseETag] accepts it. Any
// other element is skipped: junk costs only its own element, and an element
// whose closing DQUOTE is missing yields nothing. A backslash is ordinary
// data, because RFC 7232 §2.3 defines opaque-tag without quoted-string
// escaping: the first DQUOTE after the opening one closes the tag. A
// well-formed list parses exactly as the RFC says.
//
// The wildcard `*` is not an entity-tag and yields no tags. The result is
// never nil.
//
// The leniency is a documented deviation: RFC 9110 §13.1 treats a value that
// is neither `*` nor a list of entity-tags as no list at all. It is kept for
// [MatchesIfNoneMatch], where its worst outcome is one unnecessary 304, and
// not for [MatchesIfMatch]. docs/rfc7232-conformance.md has the details.
func ParseETagList(header string) []ETag {
	tags := make([]ETag, 0)

	for _, raw := range extractRawETags(header) {
		tag, ok := ParseETag(raw)
		if !ok {
			continue
		}

		tags = append(tags, tag)
	}

	return tags
}

// scannerState is the state of the element scanner in [extractRawETags].
type scannerState uint8

const (
	// scannerExpectingElement is the state at the start of the value, after
	// whitespace, and after a comma: the next byte may open an element.
	scannerExpectingElement scannerState = iota
	// scannerAfterWeakIndicator saw the `W` of a weakness indicator.
	scannerAfterWeakIndicator
	// scannerAfterWeakPrefix saw `W/` and waits for the opening DQUOTE.
	scannerAfterWeakPrefix
	// scannerInsideTag collects the text of an element since its opening DQUOTE.
	scannerInsideTag
	// scannerOutsideTag skips junk until the next comma.
	scannerOutsideTag
)

// extractRawETags returns the raw text of every element shaped like an
// entity-tag, in order: `[ "W/" ] DQUOTE ... DQUOTE`.
//
// An element starts at the beginning of the value, after whitespace, or after
// a comma. Its opening DQUOTE is the first byte of the element or follows
// `W/`; the first DQUOTE after it closes the element. Junk is skipped up to
// the next comma and cannot affect the elements after it.
//
// The scanner advances one byte per step. spec/lean/ETagSpec/GoModel.lean
// transcribes it; the conformance*_test.go files check Go against that
// transcription on the corpus in spec/lean/corpus, and
// spec/lean/ETagSpec/Conformance.lean proves the junk property for the
// transcription (extractRawETags_junk, extractRawETags_tag_junk).
func extractRawETags(list string) []string {
	var tags []string

	state := scannerExpectingElement
	start := 0

	for index := range len(list) {
		switch state {
		case scannerExpectingElement:
			if next := expectingStep(list[index]); next != state {
				start, state = index, next
			}
		case scannerAfterWeakIndicator, scannerAfterWeakPrefix:
			state = weakPrefixStep(state == scannerAfterWeakPrefix, list[index])
		case scannerInsideTag:
			if list[index] == '"' {
				tags = append(tags, list[start:index+1])
				state = scannerOutsideTag
			}
		case scannerOutsideTag:
			state = outsideStep(list[index])
		}
	}

	return tags
}

// expectingStep returns the state after reading c at the start of an element.
func expectingStep(c byte) scannerState {
	switch {
	case isASCIISpace(c) || c == ',':
		return scannerExpectingElement
	case c == '"':
		return scannerInsideTag
	case c == 'W':
		return scannerAfterWeakIndicator
	default:
		return scannerOutsideTag
	}
}

// weakPrefixStep returns the state after reading c behind a `W` (afterSlash
// false) or behind `W/` (afterSlash true). The element is junk unless the
// weakness indicator is followed by an opening DQUOTE.
func weakPrefixStep(afterSlash bool, c byte) scannerState {
	switch {
	case afterSlash && c == '"':
		return scannerInsideTag
	case !afterSlash && c == '/':
		return scannerAfterWeakPrefix
	case c == ',':
		return scannerExpectingElement
	default:
		return scannerOutsideTag
	}
}

// outsideStep returns the state after reading c inside junk.
func outsideStep(c byte) scannerState {
	if c == ',' {
		return scannerExpectingElement
	}

	return scannerOutsideTag
}

// isASCIISpace reports whether c is one of the six ASCII whitespace
// characters that strings.TrimSpace strips.
func isASCIISpace(c byte) bool {
	switch c {
	case ' ', '\t', '\n', '\v', '\f', '\r':
		return true
	default:
		return false
	}
}

// MatchesIfNoneMatch reports whether tag matches the If-None-Match header
// value using the RFC 7232 §2.3.2 weak comparison function. The header value
// may be "*" (wildcard, matches any existing representation) or a
// comma-separated list of entity-tags.
//
// The value is read as [ParseETagList] reads it. For a malformed value, where
// RFC 9110 §13.1.2 says the condition is true and the method is performed,
// this can still report a match (deviation D4). At worst that costs one
// unnecessary 304.
//
// This is the comparison function used by the middleware for cache validation.
func MatchesIfNoneMatch(tag ETag, headerValue string) bool {
	if strings.TrimSpace(headerValue) == wildcard {
		return true
	}

	return slices.ContainsFunc(ParseETagList(headerValue), tag.WeakEqual)
}

// MatchesIfMatch reports whether the If-Match condition holds for tag. The
// header value may be "*" (wildcard, matches any existing representation) or a
// list of entity-tags, compared with the RFC 7232 §2.3.2 strong comparison
// function, so a weak tag never matches.
//
// The value is evaluated exactly as RFC 9110 §13.1.1 prescribes: a value that
// is neither "*" nor a list of entity-tags never matches ("Otherwise, the
// condition is false"). Nothing is salvaged from a malformed value, because
// this precondition guards unsafe methods.
//
// Applications should call this in their handlers to evaluate If-Match
// preconditions for unsafe methods (PUT, POST, DELETE) to prevent lost updates.
func MatchesIfMatch(tag ETag, headerValue string) bool {
	field, ok := parsePrecondition(headerValue)
	if !ok {
		return false
	}

	if field.wildcard {
		return true
	}

	return slices.ContainsFunc(field.tags, tag.StrongEqual)
}

// precondition is a parsed If-Match or If-None-Match field value.
type precondition struct {
	// wildcard is set when the value is `*`.
	wildcard bool
	// tags lists the entity-tags of a list value, in order.
	tags []ETag
}

// owsCutset is RFC 9110 optional whitespace: `OWS = *( SP / HTAB )` (§5.6.3).
const owsCutset = " \t"

const (
	etagcExclamation = 0x21 // %x21: the only etagc below the %x23-7E range
	etagcRangeFirst  = 0x23 // %x23-7E: VCHAR except DQUOTE
	etagcRangeLast   = 0x7E
	obsTextFirst     = 0x80 // obs-text: %x80-FF
)

// parsePrecondition parses a field value the way RFC 9110 §13.1 defines it:
// `*`, or a list of entity-tags under the recipient form of the list rule
// (§5.6.1.2), where empty elements are ignored. Every other value is
// rejected. Nothing is salvaged, unlike in [ParseETagList].
//
// The empty opaque-tag `""` is a valid element there, but it is left out of
// the tags: an ETag with an empty opaque value is the zero value and means
// "no tag".
func parsePrecondition(fieldValue string) (precondition, bool) {
	if trimOWS(fieldValue) == wildcard {
		return precondition{wildcard: true, tags: nil}, true
	}

	var tags []ETag

	value := strings.TrimLeft(fieldValue, owsCutset)
	if tag, rest, ok := parseETagPrefix(value); ok {
		tags, value = appendNonEmpty(tags, tag), rest
	}

	for value != "" {
		value = strings.TrimLeft(value, owsCutset)
		if value == "" {
			break
		}

		if value[0] != ',' {
			return precondition{wildcard: false, tags: nil}, false
		}

		value = strings.TrimLeft(value[1:], owsCutset)

		if tag, rest, ok := parseETagPrefix(value); ok {
			tags, value = appendNonEmpty(tags, tag), rest
		}
	}

	return precondition{wildcard: false, tags: tags}, true
}

// parseETagPrefix parses one entity-tag per the RFC 7232 §2.3 ABNF from the
// start of s and returns the rest of s. The empty opaque-tag `""` parses.
func parseETagPrefix(s string) (ETag, string, bool) {
	strength := Strong

	if strings.HasPrefix(s, "W/") {
		strength = Weak
		s = s[weakPrefixLen:]
	}

	if s == "" || s[0] != '"' {
		return ETag{}, "", false //nolint:exhaustruct_v5 // zero value signals parse failure
	}

	opaque, rest, ok := splitOpaqueTag(s[1:])
	if !ok {
		return ETag{}, "", false //nolint:exhaustruct_v5 // zero value signals parse failure
	}

	return ETag{
		opaque:   opaque,
		strength: strength,
	}, rest, true
}

// splitOpaqueTag splits `*etagc DQUOTE` from the start of s, which must be
// the text after the opening DQUOTE. The DQUOTE that follows the opaque value
// ends it, because DQUOTE is not an etagc.
func splitOpaqueTag(s string) (string, string, bool) {
	end := strings.IndexByte(s, '"')
	if end < 0 || !allEtagc(s[:end]) {
		return "", "", false
	}

	return s[:end], s[end+1:], true
}

// isEtagc reports whether c is RFC 7232 §2.3 etagc: `%x21 / %x23-7E /
// obs-text`, which is every VCHAR except DQUOTE, plus obs-text.
func isEtagc(c byte) bool {
	return c == etagcExclamation || (c >= etagcRangeFirst && c <= etagcRangeLast) || c >= obsTextFirst
}

// allEtagc reports whether every byte of s is an etagc.
func allEtagc(s string) bool {
	for index := range len(s) {
		if !isEtagc(s[index]) {
			return false
		}
	}

	return true
}

// trimOWS strips leading and trailing optional whitespace. RFC 9110 §5.5: a
// field value does not include it.
func trimOWS(s string) string {
	return strings.Trim(s, owsCutset)
}

// appendNonEmpty appends tag unless its opaque value is empty. RFC 7232 §2.3
// allows the entity-tag `""`, but an ETag with an empty opaque value is the
// zero value and means "no tag".
func appendNonEmpty(tags []ETag, tag ETag) []ETag {
	if tag.opaque == "" {
		return tags
	}

	return append(tags, tag)
}
