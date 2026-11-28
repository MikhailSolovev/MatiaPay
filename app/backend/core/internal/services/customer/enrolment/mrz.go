package enrolment

import (
	"errors"
	"strings"
	"time"
)

// The documents a customer may enrol with, by the first letter of the document code:
// P is a passport, I, A and C are identity cards.
const documentTypes = "PIAC"

var (
	errMRZFormat     = errors.New("mrz: not the zone of a passport or an identity card")
	errMRZCheckDigit = errors.New("mrz: a check digit does not match")
)

// idDocument is what the machine-readable zone of an ID document says (ICAO 9303).
type idDocument struct {
	// Type is the first letter of the document code.
	Type string
	// Country is the issuing state, three letters.
	Country string
	Number  string
	// Expiry is the last day the document is valid, YYMMDD.
	Expiry     string
	Surname    string
	GivenNames string
}

// parseMRZ reads the zone of a passport (two lines of 44), an identity card (three lines of
// 30) or the older two lines of 36, joined by "\n".
// shortcut: a document number longer than 9 characters (some identity cards continue it in
// the optional field) fails its check digit and is refused; upgrade when such a country launches.
func parseMRZ(text string) (*idDocument, error) {
	lines := strings.Split(strings.TrimSpace(text), "\n")
	for i, line := range lines {
		lines[i] = strings.TrimSpace(line)

		// Only these characters, so the positions below are safe to cut at.
		if strings.Trim(lines[i], "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789<") != "" {
			return nil, errMRZFormat
		}
	}

	// The number and the expiry date, each with its check digit behind it.
	var number, expiry, names string

	switch {
	case len(lines) == 3 && len(lines[0]) == 30 && len(lines[1]) == 30 && len(lines[2]) == 30:
		number, expiry, names = lines[0][5:15], lines[1][8:15], lines[2]
	case len(lines) == 2 && len(lines[0]) == len(lines[1]) && (len(lines[0]) == 44 || len(lines[0]) == 36):
		number, expiry, names = lines[1][0:10], lines[1][21:28], lines[0][5:]
	default:
		return nil, errMRZFormat
	}

	if !strings.Contains(documentTypes, lines[0][:1]) {
		return nil, errMRZFormat
	}

	if !checkDigitMatches(number) || !checkDigitMatches(expiry) {
		return nil, errMRZCheckDigit
	}

	surname, givenNames, _ := strings.Cut(strings.TrimRight(names, "<"), "<<")

	return &idDocument{
		Type:       lines[0][:1],
		Country:    strings.TrimRight(lines[0][2:5], "<"),
		Number:     strings.TrimRight(number[:9], "<"),
		Expiry:     expiry[:6],
		Surname:    strings.ReplaceAll(surname, "<", " "),
		GivenNames: strings.ReplaceAll(givenNames, "<", " "),
	}, nil
}

// Expired tells whether the document's last valid day has passed.
func (d *idDocument) Expired(now time.Time) bool {
	// Both are YYMMDD of this century: a document is valid for ten years at most.
	return d.Expiry < now.Format("060102")
}

// DisplayName is the first name and the initial of the surname, e.g. "Anna K.".
func (d *idDocument) DisplayName() string {
	first, _, _ := strings.Cut(d.GivenNames, " ")
	if first == "" {
		return capitalise(d.Surname)
	}

	return capitalise(first) + " " + d.Surname[:1] + "."
}

// checkDigitMatches tells whether the last character of the field is the check digit of the
// characters before it: their values times 7, 3, 1, 7, 3, 1, ..., summed, modulo 10.
func checkDigitMatches(field string) bool {
	weights := [3]int{7, 3, 1}
	sum := 0

	for i, character := range field[:len(field)-1] {
		switch {
		case character >= '0' && character <= '9':
			sum += int(character-'0') * weights[i%3]
		case character >= 'A' && character <= 'Z':
			sum += int(character-'A'+10) * weights[i%3]
		}
		// The filler "<" counts as 0.
	}

	return int(field[len(field)-1])-'0' == sum%10
}

// capitalise turns the zone's "ANNA" into "Anna".
func capitalise(name string) string {
	if name == "" {
		return ""
	}

	return name[:1] + strings.ToLower(name[1:])
}
