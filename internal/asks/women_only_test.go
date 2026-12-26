package asks_test

import (
	"context"
	"errors"
	"sync"
	"testing"

	"github.com/google/uuid"

	"carpool/internal/asks"
)

// Women drivers only has to reach the offer already on the driver's phone, the
// way a block does: the matcher applies it when the offer is made, and it can
// change before the driver answers.

func TestAcceptRefusesAfterThePassengerAsksForWomenDriversOnly(t *testing.T) {
	f := newFixture(t)
	mustExec(t, f, `UPDATE users SET gender = 'male' WHERE id = $1`, f.driverID)
	mustExec(t, f, `UPDATE users SET gender = 'female', women_only = true WHERE id = $1`, f.passengerID)

	_, err := f.service().Accept(context.Background(), f.askID, f.driverID)
	if !errors.Is(err, asks.ErrAskNotPending) {
		t.Fatalf("Accept: %v, want ErrAskNotPending", err)
	}
}

func TestAcceptRefusesAfterTheDriverIsNoLongerAWoman(t *testing.T) {
	f := newFixture(t)
	mustExec(t, f, `UPDATE users SET gender = 'female', women_only = true WHERE id = $1`, f.passengerID)
	mustExec(t, f, `UPDATE users SET gender = 'other' WHERE id = $1`, f.driverID)

	_, err := f.service().Accept(context.Background(), f.askID, f.driverID)
	if !errors.Is(err, asks.ErrAskNotPending) {
		t.Fatalf("Accept: %v, want ErrAskNotPending", err)
	}
}

func TestAcceptStillWorksForAWomanDriver(t *testing.T) {
	f := newFixture(t)
	mustExec(t, f, `UPDATE users SET gender = 'female' WHERE id = $1`, f.driverID)
	mustExec(t, f, `UPDATE users SET gender = 'female', women_only = true WHERE id = $1`, f.passengerID)

	if _, err := f.service().Accept(context.Background(), f.askID, f.driverID); err != nil {
		t.Fatalf("Accept: %v", err)
	}
}

func TestAcceptRefusesMalePassengerForWomenOnlyDriver(t *testing.T) {
	f := newFixture(t)
	mustExec(t, f, `UPDATE users SET gender = 'female', women_only = true WHERE id = $1`, f.driverID)
	mustExec(t, f, `UPDATE users SET gender = 'male' WHERE id = $1`, f.passengerID)

	_, err := f.service().Accept(context.Background(), f.askID, f.driverID)
	if !errors.Is(err, asks.ErrAskNotPending) {
		t.Fatalf("Accept: %v, want ErrAskNotPending", err)
	}
}

func TestAcceptRefusesLaterPassengerAfterWomenOnlyRider(t *testing.T) {
	f := newFixture(t)
	mustExec(t, f, `UPDATE users SET gender = 'female' WHERE id = $1`, f.driverID)
	mustExec(t, f, `UPDATE users SET gender = 'female', women_only = true WHERE id = $1`, f.passengerID)
	second := uuid.New()
	mustExec(t, f, `INSERT INTO users (id, date_of_birth, phone, name, home_region_id, gender)
		VALUES ($1, DATE '1990-01-01', $2, 'Second', (SELECT home_region_id FROM users WHERE id = $3), 'male')`,
		second, "+306900000099", f.passengerID)
	_, secondAsk := f.newAsk("", second)
	if _, err := f.service().Accept(context.Background(), f.askID, f.driverID); err != nil {
		t.Fatalf("first Accept: %v", err)
	}
	if _, err := f.service().Accept(context.Background(), secondAsk, f.driverID); !errors.Is(err, asks.ErrAskNotPending) {
		t.Fatalf("later Accept: %v, want ErrAskNotPending", err)
	}
}

func TestAcceptRefusesWomenOnlyPassengerAfterMaleRider(t *testing.T) {
	f := newFixture(t)
	mustExec(t, f, `UPDATE users SET gender = 'female' WHERE id = $1`, f.driverID)
	mustExec(t, f, `UPDATE users SET gender = 'male' WHERE id = $1`, f.passengerID)
	if _, err := f.service().Accept(context.Background(), f.askID, f.driverID); err != nil {
		t.Fatalf("male rider Accept: %v", err)
	}
	woman := uuid.New()
	mustExec(t, f, `INSERT INTO users (id, date_of_birth, phone, name, home_region_id, gender, women_only)
		VALUES ($1, DATE '1990-01-01', $2, 'Women only', (SELECT home_region_id FROM users WHERE id = $3), 'female', true)`,
		woman, "+306900000097", f.passengerID)
	_, womenAsk := f.newAsk("", woman)
	if _, err := f.service().Accept(context.Background(), womenAsk, f.driverID); !errors.Is(err, asks.ErrAskNotPending) {
		t.Fatalf("women-only Accept: %v, want ErrAskNotPending", err)
	}
}

func TestConcurrentAcceptsSeatAtMostOneIncompatiblePassenger(t *testing.T) {
	f := newFixture(t)
	mustExec(t, f, `UPDATE users SET gender = 'female' WHERE id = $1`, f.driverID)
	mustExec(t, f, `UPDATE users SET gender = 'male' WHERE id = $1`, f.passengerID)
	second := uuid.New()
	mustExec(t, f, `INSERT INTO users (id, date_of_birth, phone, name, home_region_id, gender, women_only)
		VALUES ($1, DATE '1990-01-01', $2, 'Women only', (SELECT home_region_id FROM users WHERE id = $3), 'female', true)`,
		second, "+306900000098", f.passengerID)
	_, secondAsk := f.newAsk("", second)

	start := make(chan struct{})
	var wg sync.WaitGroup
	var errs [2]error
	wg.Add(2)
	go func() {
		defer wg.Done()
		<-start
		_, errs[0] = f.service().Accept(context.Background(), f.askID, f.driverID)
	}()
	go func() {
		defer wg.Done()
		<-start
		_, errs[1] = f.service().Accept(context.Background(), secondAsk, f.driverID)
	}()
	close(start)
	wg.Wait()
	var bookings int
	must(t, f.pool.QueryRow(context.Background(), `SELECT count(*) FROM bookings WHERE occurrence_id = $1`, f.occurrenceID).Scan(&bookings), "bookings")
	if bookings > 1 {
		t.Fatalf("concurrent incompatible accepts created %d bookings (errors: %v, %v)", bookings, errs[0], errs[1])
	}
}
