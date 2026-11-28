package enrolment

import (
	"testing"
	"time"

	"github.com/stretchr/testify/require"
)

func TestParseMRZ(t *testing.T) {
	tests := []struct {
		name            string
		mrz             string
		want            *idDocument
		wantDisplayName string
		wantErr         error
	}{
		{
			// The specimen of ICAO 9303 part 4.
			name: "passport",
			mrz: "P<UTOERIKSSON<<ANNA<MARIA<<<<<<<<<<<<<<<<<<<\n" +
				"L898902C36UTO7408122F1204159ZE184226B<<<<<10",
			want: &idDocument{
				Type: "P", Country: "UTO", Number: "L898902C3", Expiry: "120415", Surname: "ERIKSSON", GivenNames: "ANNA MARIA",
			},
			wantDisplayName: "Anna E.",
		},
		{
			// The specimen of ICAO 9303 part 5, as Apple Vision may return it: with spaces around the lines.
			name: "identity card",
			mrz: " I<UTOD231458907<<<<<<<<<<<<<<<\r\n" +
				"7408122F1204159UTO<<<<<<<<<<<6\r\n" +
				"ERIKSSON<<ANNA<MARIA<<<<<<<<<<\r\n",
			want: &idDocument{
				Type: "I", Country: "UTO", Number: "D23145890", Expiry: "120415", Surname: "ERIKSSON", GivenNames: "ANNA MARIA",
			},
			wantDisplayName: "Anna E.",
		},
		{
			// The specimen of ICAO 9303 part 6.
			name: "identity card of the older size",
			mrz: "I<UTOERIKSSON<<ANNA<MARIA<<<<<<<<<<<\n" +
				"D231458907UTO7408122F1204159<<<<<<<6",
			want: &idDocument{
				Type: "I", Country: "UTO", Number: "D23145890", Expiry: "120415", Surname: "ERIKSSON", GivenNames: "ANNA MARIA",
			},
			wantDisplayName: "Anna E.",
		},
		{
			name: "a holder with one name",
			mrz: "P<UTOMADONNA<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<\n" +
				"L898902C36UTO7408122F1204159ZE184226B<<<<<10",
			want: &idDocument{
				Type: "P", Country: "UTO", Number: "L898902C3", Expiry: "120415", Surname: "MADONNA",
			},
			wantDisplayName: "Madonna",
		},
		{
			name: "a digit of the number misread",
			mrz: "P<UTOERIKSSON<<ANNA<MARIA<<<<<<<<<<<<<<<<<<<\n" +
				"L898902C46UTO7408122F1204159ZE184226B<<<<<10",
			wantErr: errMRZCheckDigit,
		},
		{
			name: "a digit of the expiry date misread",
			mrz: "P<UTOERIKSSON<<ANNA<MARIA<<<<<<<<<<<<<<<<<<<\n" +
				"L898902C36UTO7408122F1304159ZE184226B<<<<<10",
			wantErr: errMRZCheckDigit,
		},
		{
			name: "a visa",
			mrz: "V<UTOERIKSSON<<ANNA<MARIA<<<<<<<<<<<<<<<<<<<\n" +
				"L8988901C4XXX4009078F96121096ZE184226B<<<<<<",
			wantErr: errMRZFormat,
		},
		{
			name:    "a line cut short",
			mrz:     "P<UTOERIKSSON<<ANNA<MARIA<<<<<<<<<<<<<<<<<<<\nL898902C36UTO7408122F1204159",
			wantErr: errMRZFormat,
		},
		{
			name: "a character no zone has",
			mrz: "P<UTOERIKSSON<<ÄNNA<MARIA<<<<<<<<<<<<<<<<<<\n" +
				"L898902C36UTO7408122F1204159ZE184226B<<<<<10",
			wantErr: errMRZFormat,
		},
		{
			name:    "nothing",
			wantErr: errMRZFormat,
		},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			got, err := parseMRZ(tt.mrz)

			require.ErrorIs(t, err, tt.wantErr)
			require.Equal(t, tt.want, got)

			if tt.want != nil {
				require.Equal(t, tt.wantDisplayName, got.DisplayName())
			}
		})
	}
}

func TestIDDocument_Expired(t *testing.T) {
	document := &idDocument{Expiry: "120415"}

	require.False(t, document.Expired(time.Date(2012, time.April, 15, 23, 0, 0, 0, time.UTC)), "the last valid day")
	require.True(t, document.Expired(time.Date(2012, time.April, 16, 0, 0, 0, 0, time.UTC)), "the day after")
	require.False(t, document.Expired(time.Date(2009, time.December, 31, 0, 0, 0, 0, time.UTC)), "years before")
}
