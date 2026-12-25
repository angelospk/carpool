// Command guest-stop makes a stop for the QR pages and draws its poster. Run by
// the operator on the server: there is no way to do this over HTTP.
//
//	guest-stop -slug alex-ktel -label "Αλεξανδρούπολη, ΚΤΕΛ" \
//	    -lat 40.8457 -lon 25.8739 > alex-ktel.svg
//
// The poster goes to standard output and the address to standard error, so that
// it also works inside the server's container, which has no writable disk:
//
//	docker compose exec -T api /guest-stop ... > alex-ktel.svg
//
// Running it again with the same slug moves or renames the stop.
package main

import (
	"context"
	"flag"
	"fmt"
	"os"
	"strings"

	"github.com/jackc/pgx/v5/pgxpool"

	"carpool/internal/config"
	"carpool/internal/guest"
)

func main() {
	slug := flag.String("slug", "", "the address of the stop: a-z, 0-9 and -")
	label := flag.String("label", "", "what the sign says")
	lat := flag.Float64("lat", 0, "latitude")
	lon := flag.Float64("lon", 0, "longitude")
	flag.Parse()

	if err := run(*slug, *label, *lat, *lon); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}

func run(slug, label string, lat, lon float64) error {
	if slug == "" || strings.TrimSpace(label) == "" || lat == 0 || lon == 0 {
		flag.Usage()
		return fmt.Errorf("-slug, -label, -lat and -lon are all needed")
	}
	cfg, err := config.Load(os.LookupEnv)
	if err != nil {
		return err
	}
	if cfg.PublicBaseURL == "" {
		return fmt.Errorf("PUBLIC_BASE_URL is not set, so the QR would point nowhere")
	}
	ctx := context.Background()
	pool, err := pgxpool.New(ctx, cfg.DatabaseURL)
	if err != nil {
		return fmt.Errorf("connecting: %w", err)
	}
	defer pool.Close()

	stop, err := (&guest.Service{Pool: pool}).CreateStop(ctx, slug, label, lat, lon)
	if err != nil {
		return fmt.Errorf("creating the stop: %w", err)
	}
	link := strings.TrimRight(cfg.PublicBaseURL, "/") + "/s/" + stop.Slug
	svg, err := guest.Poster(stop.Label, link)
	if err != nil {
		return err
	}
	fmt.Fprintln(os.Stderr, link)
	_, err = os.Stdout.WriteString(svg)
	return err
}
