package auth

import (
	"context"
	"errors"
	"testing"
)

func TestFakeIdentityVerifierRequiresExplicitOptIn(t *testing.T) {
	claims := IdentityClaims{Provider: ProviderGoogle, Subject: "subject-1"}
	disabled := NewFakeIdentityVerifier(false)
	disabled.Add("token", claims)
	if _, err := disabled.Verify(context.Background(), ProviderGoogle, "token"); err == nil {
		t.Fatal("disabled fake verifier accepted a token")
	}
	enabled := NewFakeIdentityVerifier(true)
	enabled.Add("token", claims)
	got, err := enabled.Verify(context.Background(), ProviderGoogle, "token")
	if err != nil || got.Subject != claims.Subject {
		t.Fatalf("Verify = %#v, %v", got, err)
	}
	if _, err := enabled.Verify(context.Background(), ProviderApple, "token"); !errors.Is(err, ErrIdentityInvalid) {
		t.Fatalf("wrong provider error = %v", err)
	}
}
