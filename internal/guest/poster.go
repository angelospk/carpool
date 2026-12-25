package guest

import (
	"fmt"
	"html"
	"strings"

	"rsc.io/qr"
)

// Poster is the sheet to print for a stop, as SVG: the sign, the QR of link and
// the two lines of the «qr» screen.
func Poster(label, link string) (string, error) {
	code, err := qr.Encode(link, qr.M)
	if err != nil {
		return "", err
	}
	var path strings.Builder
	for y := range code.Size {
		for x := range code.Size {
			if code.Black(x, y) {
				fmt.Fprintf(&path, "M%d %dh1v1h-1z", x, y)
			}
		}
	}
	return fmt.Sprintf(`<svg xmlns="http://www.w3.org/2000/svg" width="274" height="450" viewBox="58 150 274 450">
<rect x="58" y="150" width="274" height="450" rx="16" fill="#0b4fb3"/>
<g text-anchor="middle" font-family="Sofia Sans Condensed, sans-serif" font-weight="700" fill="#fff">
<text x="195" y="225" font-size="30" fill="#ffcf24">%s</text>
<rect x="88" y="264" width="214" height="214" rx="10"/>
<text x="195" y="522" font-size="22">Δες ποιοι φεύγουν από εδώ</text>
<text x="195" y="554" font-size="20">Χωρίς λογαριασμό</text>
</g>
<path transform="translate(102 278) scale(%.5f)" d="%s" fill="#0e1726" shape-rendering="crispEdges"/>
</svg>
`, html.EscapeString(label), 186/float64(code.Size), path.String()), nil
}
