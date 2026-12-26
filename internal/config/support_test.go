package config

import (
	"reflect"
	"testing"
)

func TestSupportCostsAreReadOrRefused(t *testing.T) {
	got, err := ParseCosts("Server:12; Μηνύματα SMS:9,50;")
	want := []Cost{{"Server", 1200}, {"Μηνύματα SMS", 950}}
	if err != nil || !reflect.DeepEqual(got, want) {
		t.Fatalf("%v %v", got, err)
	}
	if got, err := ParseCosts(""); err != nil || got != nil {
		t.Fatalf("nothing set: %v %v", got, err)
	}
	for _, bad := range []string{"Server", "Server:x", ":3", "Server:-1", "Server:NaN"} {
		if _, err := ParseCosts(bad); err == nil {
			t.Errorf("%q was accepted", bad)
		}
	}
}
