package auth

import (
	"context"
	"errors"
	"testing"
)

func TestTheMockVerifierRefusesToStartUnlessAllowed(t *testing.T) {
	if v, err := NewFakeIdentityVerifier(false); err == nil || v != nil {
		t.Fatal("the mock started without the flag")
	}
	v, err := NewFakeIdentityVerifier(true)
	if err != nil {
		t.Fatal(err)
	}
	got, err := v.Verify(context.Background(), ProviderApple, "mock:subject-1")
	if err != nil || got.Subject != "subject-1" || got.Provider != ProviderApple {
		t.Fatalf("Verify = %#v, %v", got, err)
	}
	for _, bad := range []string{"", "mock:", "mock:  ", "real-token"} {
		if _, err := v.Verify(context.Background(), ProviderGoogle, bad); !errors.Is(err, ErrIdentityInvalid) {
			t.Errorf("%q: %v", bad, err)
		}
	}
}
