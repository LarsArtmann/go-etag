package etag

import (
	"errors"
	"net/http"
	"testing"

	errorfamily "github.com/larsartmann/go-error-family"
)

func TestRegisterErrorClassifications_DoesNotPanic(t *testing.T) {
	t.Parallel()

	// RegisterErrorClassifications is idempotent; calling it multiple times
	// must not panic or corrupt state.
	RegisterErrorClassifications()
	RegisterErrorClassifications()
}

func TestRegisterErrorClassifications_ClassifiesHTTPErrors(t *testing.T) {
	t.Parallel()

	RegisterErrorClassifications()

	tests := []struct {
		name   string
		err    error
		family errorfamily.Family
	}{
		{name: "ErrNotSupported is Infrastructure", err: http.ErrNotSupported, family: errorfamily.Infrastructure},
		{name: "ErrAbortHandler is Transient", err: http.ErrAbortHandler, family: errorfamily.Transient},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			t.Parallel()

			got := errorfamily.Classify(tt.err)
			if got != tt.family {
				t.Errorf("Classify(%v) = %s, want %s", tt.err, got, tt.family)
			}
		})
	}
}

func TestRegisterErrorClassifications_RegistersAllTemplates(t *testing.T) {
	t.Parallel()

	RegisterErrorClassifications()

	codes := allETagErrorCodes

	registered := make(map[string]struct{}, len(codes))
	for _, code := range codes {
		registered[code] = struct{}{}
	}

	for _, code := range codes {
		t.Run(code, func(t *testing.T) {
			t.Parallel()

			tmpl, ok := errorfamily.TemplateForCode(code)
			if !ok {
				t.Fatalf("TemplateForCode(%q) returned ok=false, want registered template", code)
			}

			if tmpl.What == "" {
				t.Errorf("template for %q has empty What field", code)
			}

			if tmpl.Why == "" {
				t.Errorf("template for %q has empty Why field", code)
			}

			if tmpl.Fix == "" {
				t.Errorf("template for %q has empty Fix field", code)
			}

			if tmpl.WayOut == "" {
				t.Errorf("template for %q has empty WayOut field", code)
			}
		})
	}

	for code := range errorTemplates {
		if _, ok := registered[code]; !ok {
			t.Errorf("errorTemplates has entry for unknown code %q", code)
		}
	}

	for _, code := range codes {
		if _, ok := errorTemplates[code]; !ok {
			t.Errorf("errorTemplates is missing an entry for code %q", code)
		}
	}
}

// TestNewInvalidConfig_ReturnsFreshInstances pins the property the Validate
// path relies on: every call hands out its own instance, so context added to
// one invalid-config error never shows up on another, and each still matches
// the sentinel by code and family.
func TestNewInvalidConfig_ReturnsFreshInstances(t *testing.T) {
	t.Parallel()

	first := newInvalidConfig()
	second := newInvalidConfig()

	if first == second {
		t.Fatal("newInvalidConfig() returned the same instance twice")
	}

	contextual := first.WithContextf("max_buffer_size", "%d", 0)
	if !contextual.HasContext("max_buffer_size") {
		t.Error("the contextual copy lost its context")
	}

	if second.HasContext("max_buffer_size") || first.HasContext("max_buffer_size") {
		t.Error("context added to one instance reached another")
	}

	for name, err := range map[string]error{
		"contextual": contextual,
		"first":      first,
		"second":     second,
	} {
		if !errors.Is(err, ErrInvalidConfig) {
			t.Errorf("errors.Is(%s, ErrInvalidConfig) = false, want true", name)
		}
	}
}
