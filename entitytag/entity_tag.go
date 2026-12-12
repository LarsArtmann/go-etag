package entitytag

import (
	"strings"
)

// Strength classifies entity-tag comparison semantics per RFC 7232 §2.1.
//
// A Strong validator is guaranteed to change whenever the representation data
// changes. A Weak validator may not change for every representation change,
// making it suitable for cache validation but not for lost-update prevention.
//
// The default FNV-64a hash (see [DefaultETagConfig]) produces Strong entity-tags
// with a practical collision resistance of ~4.3 billion distinct bodies
// (birthday bound). For applications requiring higher guarantees, provide a
// collision-resistant hash function via [ETagConfig.HashFunc].
type Strength int

const (
	// Strong means the entity-tag is a strong validator per RFC 7232 §2.1.
	// Strong validators are usable for all conditional requests: cache
	// validation, range requests, and lost-update prevention.
	Strong Strength = iota

	// Weak means the entity-tag is a weak validator per RFC 7232 §2.1.
	// Weak validators are suitable for cache validation but cannot be used
	// with If-Match for lost-update prevention.
	Weak
)

// IsValid reports whether s is one of the defined Strength values.
func (s Strength) IsValid() bool {
	return s == Strong || s == Weak
}

// ETag is an RFC 7232 §2.3 entity-tag: an opaque validator with a strength.
//
// The zero value ETag{} represents an absent or invalid tag. Use [IsValid] to
// check whether a tag carries a meaningful opaque value.
//
// ETag implements [fmt.Stringer]; its String method returns the wire-format
// representation suitable for the ETag response header (e.g. W/"abc" or "abc").
type ETag struct {
	opaque   string
	strength Strength
}

// NewETag constructs an ETag from its opaque value and strength.
// The opaque value is the unquoted content between the double quotes in the
// wire format. It must not contain double-quote characters.
func NewETag(opaque string, strength Strength) ETag {
	return ETag{
		opaque:   opaque,
		strength: strength,
	}
}

// String returns the wire-format representation of the entity-tag for use in
// HTTP headers: W/"opaque" for weak tags, "opaque" for strong tags.
func (e ETag) String() string {
	if e.strength == Weak {
		return `W/"` + e.opaque + `"`
	}

	return `"` + e.opaque + `"`
}

// OpaqueTag returns the unquoted opaque value of the entity-tag, excluding
// the surrounding double quotes and weakness indicator.
func (e ETag) OpaqueTag() string {
	return e.opaque
}

// IsWeak reports whether the entity-tag is a weak validator (RFC 7232 §2.1).
func (e ETag) IsWeak() bool {
	return e.strength == Weak
}

// IsValid reports whether the entity-tag has a non-empty opaque value.
// The zero value ETag{} is not valid.
func (e ETag) IsValid() bool {
	return e.opaque != ""
}

// StrongEqual reports whether two entity-tags are equivalent using the RFC
// 7232 §2.3.2 strong comparison function: both must be strong validators and
// their opaque-tags must match character-by-character.
//
// Strong comparison is required for If-Match (RFC 7232 §3.1).
func (e ETag) StrongEqual(o ETag) bool {
	return e.strength == Strong && o.strength == Strong && e.opaque == o.opaque
}

// WeakEqual reports whether two entity-tags are equivalent using the RFC 7232
// §2.3.2 weak comparison function: their opaque-tags must match
// character-by-character, regardless of either being tagged as weak.
//
// Weak comparison is used for If-None-Match (RFC 7232 §3.2).
func (e ETag) WeakEqual(o ETag) bool {
	return e.opaque == o.opaque
}

// ParseETag parses a single entity-tag from its wire-format representation
// and reports whether it succeeded.
//
// The parse is lenient in three documented ways; docs/rfc7232-conformance.md
// lists them next to the machine-checked reference:
//
//   - Surrounding whitespace is removed with strings.TrimSpace, which strips
//     more than the RFC's optional whitespace (SP and HTAB).
//   - The characters between the quotes are not checked against the etagc
//     set of RFC 7232 §2.3: any content is accepted as the opaque value.
//   - The empty opaque-tag `""`, which the RFC allows, is rejected, because
//     the zero ETag means "no tag".
//
// On success the returned ETag is valid. On failure it returns ETag{} and
// false.
func ParseETag(s string) (ETag, bool) {
	body, strength := stripWeakIndicator(strings.TrimSpace(s))

	if len(body) < minETagWireLen || body[0] != '"' || body[len(body)-1] != '"' {
		return ETag{}, false //nolint:exhaustruct_v5 // zero value signals parse failure
	}

	opaque := body[1 : len(body)-1]

	if opaque == "" {
		return ETag{}, false //nolint:exhaustruct_v5 // zero value signals parse failure
	}

	return ETag{
		opaque:   opaque,
		strength: strength,
	}, true
}

// stripWeakIndicator removes a leading `W/`, the case-sensitive weakness
// indicator of RFC 7232 §2.3, and reports the strength it indicates.
func stripWeakIndicator(s string) (string, Strength) {
	if strings.HasPrefix(s, "W/") {
		return s[weakPrefixLen:], Weak
	}

	return s, Strong
}

const (
	weakPrefixLen  = 2 // len("W/")
	minETagWireLen = 2 // two double quotes: ""
	wildcard       = "*"
)
