package rules

import "testing"

func TestTheMostCarefulRuleWins(t *testing.T) {
	who, five := "group", 5
	all := []Rule{
		{Kind: Who, Action: Yes, Who: &who, Minutes: &five, Enabled: true},
		{Kind: NoRoom, Action: No, Enabled: true},
		{Kind: NoReviews, Action: Ask, Enabled: true},
	}
	for _, c := range []struct {
		name  string
		facts Facts
		want  Action
	}{
		{"a colleague close by", Facts{Coworker: true, DetourMin: 4, Reviews: 2, Fits: true}, Yes},
		{"too far round", Facts{Coworker: true, DetourMin: 6, Reviews: 2, Fits: true}, ""},
		{"not a colleague", Facts{DetourMin: 1, Reviews: 2, Fits: true}, ""},
		{"a colleague with no reviews", Facts{Coworker: true, DetourMin: 1, Fits: true}, Ask},
		{"things that do not fit", Facts{Coworker: true, DetourMin: 1}, No},
	} {
		if got := Decide(all, c.facts); got != c.want {
			t.Errorf("%s: %q, want %q", c.name, got, c.want)
		}
	}
	all[0].Enabled = false
	if got := Decide(all, Facts{Coworker: true, Reviews: 1, Fits: true}); got != "" {
		t.Errorf("a rule switched off still answered %q", got)
	}
}

func TestOnlyWhoCanSayYes(t *testing.T) {
	if (Rule{Kind: Pets, Action: Yes, Enabled: true}).Validate() == nil {
		t.Fatal("a pet rule that says yes was accepted")
	}
}
