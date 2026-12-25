package domain

// Visibility is what one route or one search says differently from the
// profile's circle settings. A nil field is the profile's.
type Visibility struct {
	// Layer is who is reached: 1 favourites, 2 my groups, 3 everybody in the
	// app, 4 also outside it.
	Layer        *int  `json:"layer,omitempty"`
	VerifiedOnly *bool `json:"verified_only,omitempty"`
	WomenOnly    *bool `json:"women_only,omitempty"`
	AlliesOnly   *bool `json:"allies_only,omitempty"`
}

// Valid reports whether every stated field can be applied.
func (v *Visibility) Valid() bool {
	return v == nil || v.Layer == nil || (*v.Layer >= 1 && *v.Layer <= 4)
}

// OrNil drops a visibility that says nothing, so it is stored as NULL.
func (v *Visibility) OrNil() *Visibility {
	if v == nil || *v == (Visibility{}) {
		return nil
	}
	return v
}
