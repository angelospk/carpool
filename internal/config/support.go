package config

import (
	"fmt"
	"math"
	"strconv"
	"strings"
)

// Cost is one running cost per month.
type Cost struct {
	Label string
	Cents int
}

// ParseCosts reads SUPPORT_COSTS: «Server:12;Μηνύματα SMS:9,50».
func ParseCosts(raw string) ([]Cost, error) {
	var out []Cost
	for _, part := range strings.Split(raw, ";") {
		if strings.TrimSpace(part) == "" {
			continue
		}
		i := strings.LastIndex(part, ":")
		if i < 0 {
			return nil, fmt.Errorf("config: SUPPORT_COSTS needs label:euro, got %q", part)
		}
		label := strings.TrimSpace(part[:i])
		eur, err := strconv.ParseFloat(strings.Replace(strings.TrimSpace(part[i+1:]), ",", ".", 1), 64)
		if err != nil || label == "" || !(eur >= 0 && eur < 1e6) {
			return nil, fmt.Errorf("config: SUPPORT_COSTS needs label:euro, got %q", part)
		}
		out = append(out, Cost{Label: label, Cents: int(math.Round(eur * 100))})
	}
	return out, nil
}
