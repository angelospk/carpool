package plates

import (
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"strings"
	"sync"
	"time"
)

// spacing is opencar's limit: one request per second per address.
const spacing = time.Second

// maxQueue is how long a lookup waits for its turn before giving up.
const maxQueue = 3 * time.Second

// Opencar is the registry at opencar.data.gov.gr.
type Opencar struct {
	base   string
	client *http.Client

	mu   sync.Mutex
	next time.Time
}

// NewOpencar returns a client for the service at base.
func NewOpencar(base string) *Opencar {
	return &Opencar{base: strings.TrimRight(base, "/"), client: &http.Client{Timeout: 10 * time.Second}}
}

// turn waits until this process may send its next request.
func (o *Opencar) turn(ctx context.Context) error {
	o.mu.Lock()
	now := time.Now()
	at := o.next
	if at.Before(now) {
		at = now
	}
	if at.Sub(now) > maxQueue {
		o.mu.Unlock()
		return ErrUnavailable
	}
	o.next = at.Add(spacing)
	o.mu.Unlock()
	select {
	case <-ctx.Done():
		return ctx.Err()
	case <-time.After(at.Sub(now)):
		return nil
	}
}

// Lookup implements Lookup.
func (o *Opencar) Lookup(ctx context.Context, plate string) (Car, error) {
	if err := o.turn(ctx); err != nil {
		return Car{}, err
	}
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, o.base+"/api/v1/vehicles/"+url.PathEscape(plate), nil)
	if err != nil {
		return Car{}, fmt.Errorf("plates: %w", err)
	}
	res, err := o.client.Do(req)
	if err != nil {
		// Not wrapped: the error holds the address, and so the plate.
		return Car{}, ErrUnavailable
	}
	defer res.Body.Close()
	switch res.StatusCode {
	case http.StatusOK:
	case http.StatusNotFound:
		return Car{}, ErrNotFound
	case http.StatusBadRequest, http.StatusUnprocessableEntity:
		return Car{}, ErrBadPlate
	default:
		return Car{}, ErrUnavailable
	}
	var body struct {
		Make    string  `json:"make"`
		Model   *string `json:"model"`
		CC      *int    `json:"engine_cc"`
		Colour  *string `json:"color"`
		First   *string `json:"first_registration_date"`
		KTEO    *string `json:"kteo_next_due"`
		Insured *string `json:"is_insured"`
	}
	if err := json.NewDecoder(io.LimitReader(res.Body, 1<<16)).Decode(&body); err != nil || body.Make == "" {
		return Car{}, ErrUnavailable
	}
	car := Car{Make: body.Make, Model: body.Model, EngineCC: body.CC, Colour: body.Colour, KTEOUntil: body.KTEO}
	if body.First != nil {
		if t, err := time.Parse(time.DateOnly, *body.First); err == nil {
			year := t.Year()
			car.FirstYear = &year
		}
	}
	if body.Insured != nil {
		// Anything but a plain yes or no is «no information».
		switch strings.ToUpper(strings.TrimSpace(*body.Insured)) {
		case "ΝΑΙ", "ΝΑΊ":
			yes := true
			car.Insured = &yes
		case "ΟΧΙ", "ΌΧΙ":
			no := false
			car.Insured = &no
		}
	}
	return car, nil
}
