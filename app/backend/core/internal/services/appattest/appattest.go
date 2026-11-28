// Package appattest checks that a request comes from our genuine app on a genuine Apple device:
// Apple's App Attest attestations (a new key) and assertions (a request signed with that key).
// The steps follow https://developer.apple.com/documentation/devicecheck/validating-apps-that-connect-to-your-server.
package appattest

import (
	"bytes"
	"crypto/ecdsa"
	"crypto/sha256"
	"crypto/x509"
	_ "embed" // for the root certificate
	"encoding/asn1"
	"encoding/base64"
	"encoding/binary"
	"errors"
	"fmt"

	"github.com/fxamacker/cbor/v2"
)

// Authenticator data: rpIdHash (32) | flags (1) | counter (4) | aaguid (16) | credentialIdLength (2) | credentialId.
const (
	counterOffset      = 33
	aaguidOffset       = 37
	credentialIDOffset = 55
)

// ErrInvalid wraps every reason an attestation or an assertion is refused.
var ErrInvalid = errors.New("app attest: not valid")

// Downloaded from https://www.apple.com/certificateauthority/Apple_App_Attestation_Root_CA.pem.
//
//go:embed apple_app_attestation_root_ca.pem
var appleRootPEM []byte

// The extension of the key's certificate that holds the nonce.
var nonceExtension = asn1.ObjectIdentifier{1, 2, 840, 113635, 100, 8, 2}

type Verifier struct {
	appIDHash [sha256.Size]byte
	aaguid    []byte
	roots     *x509.CertPool
}

// New returns a verifier for the app with this id, "<team id>.<bundle id>". development picks the
// App Attest environment the keys must come from. roots are the trusted roots: AppleRoots outside tests.
func New(appID string, development bool, roots *x509.CertPool) *Verifier {
	aaguid := []byte("appattest\x00\x00\x00\x00\x00\x00\x00")
	if development {
		aaguid = []byte("appattestdevelop")
	}

	return &Verifier{appIDHash: sha256.Sum256([]byte(appID)), aaguid: aaguid, roots: roots}
}

// AppleRoots is the pool with Apple's App Attestation root CA.
func AppleRoots() *x509.CertPool {
	roots := x509.NewCertPool()
	if !roots.AppendCertsFromPEM(appleRootPEM) {
		panic("appattest: the embedded Apple root CA is not a certificate")
	}

	return roots
}

// Attestation checks the attestation object of a new key and returns the key, PKIX DER.
// keyID is the key id the app got from generateKey; clientDataHash is what it passed to attestKey.
func (v *Verifier) Attestation(object []byte, keyID string, clientDataHash []byte) ([]byte, error) {
	var attestation struct {
		Format    string `cbor:"fmt"`
		Statement struct {
			// The key's certificate, then the intermediates up to Apple's root.
			Certificates [][]byte `cbor:"x5c"`
		} `cbor:"attStmt"`
		AuthData []byte `cbor:"authData"`
	}
	if err := cbor.Unmarshal(object, &attestation); err != nil {
		return nil, invalid("attestation object: %v", err)
	}

	if attestation.Format != "apple-appattest" || len(attestation.Statement.Certificates) == 0 {
		return nil, invalid("not an App Attest attestation")
	}

	// 1. The key's certificate chains to Apple's root.
	certificate, err := v.verifyChain(attestation.Statement.Certificates)
	if err != nil {
		return nil, err
	}

	// 2-4. The certificate holds SHA-256(authData || clientDataHash): the attestation is for our challenge.
	nonce, err := certificateNonce(certificate)
	if err != nil {
		return nil, err
	}

	if want := sha256.Sum256(append(bytes.Clone(attestation.AuthData), clientDataHash...)); !bytes.Equal(nonce, want[:]) {
		return nil, invalid("attestation is for another challenge")
	}

	// 5. The key id is the SHA-256 of the public key.
	publicKey, ok := certificate.PublicKey.(*ecdsa.PublicKey)
	if !ok {
		return nil, invalid("key is not ECDSA")
	}

	point, err := publicKey.Bytes()
	if err != nil {
		return nil, invalid("public key: %v", err)
	}

	wantKeyID := sha256.Sum256(point)

	gotKeyID, err := base64.StdEncoding.DecodeString(keyID)
	if err != nil || !bytes.Equal(gotKeyID, wantKeyID[:]) {
		return nil, invalid("key id does not match the attested key")
	}

	// 6-9. The key belongs to our app, is new, and comes from the expected environment.
	authData := attestation.AuthData
	if len(authData) < credentialIDOffset {
		return nil, invalid("authenticator data is too short")
	}

	switch {
	case !bytes.Equal(authData[:sha256.Size], v.appIDHash[:]):
		return nil, invalid("key belongs to another app")
	case binary.BigEndian.Uint32(authData[counterOffset:]) != 0:
		return nil, invalid("key was already used")
	case !bytes.Equal(authData[aaguidOffset:aaguidOffset+len(v.aaguid)], v.aaguid):
		return nil, invalid("key is from another App Attest environment")
	case !bytes.Equal(credentialID(authData), gotKeyID):
		return nil, invalid("credential id is not the key id")
	}

	der, err := x509.MarshalPKIXPublicKey(publicKey)
	if err != nil {
		return nil, invalid("public key: %v", err)
	}

	return der, nil
}

// Assertion checks an assertion made with an attested key, PKIX DER, and returns its counter.
// The caller must refuse a counter that did not grow: that is a replayed assertion.
// clientDataHash is what the app passed to generateAssertion.
func (v *Verifier) Assertion(object, publicKey, clientDataHash []byte) (uint32, error) {
	var assertion struct {
		Signature []byte `cbor:"signature"`
		AuthData  []byte `cbor:"authenticatorData"`
	}
	if err := cbor.Unmarshal(object, &assertion); err != nil {
		return 0, invalid("assertion object: %v", err)
	}

	if len(assertion.AuthData) < aaguidOffset {
		return 0, invalid("authenticator data is too short")
	}

	key, err := x509.ParsePKIXPublicKey(publicKey)
	if err != nil {
		return 0, invalid("public key: %v", err)
	}

	ecdsaKey, ok := key.(*ecdsa.PublicKey)
	if !ok {
		return 0, invalid("key is not ECDSA")
	}

	// The device signs nonce = SHA-256(authData || clientDataHash) with ECDSA over SHA-256.
	nonce := sha256.Sum256(append(bytes.Clone(assertion.AuthData), clientDataHash...))
	digest := sha256.Sum256(nonce[:])

	if !ecdsa.VerifyASN1(ecdsaKey, digest[:], assertion.Signature) {
		return 0, invalid("signature does not match")
	}

	if !bytes.Equal(assertion.AuthData[:sha256.Size], v.appIDHash[:]) {
		return 0, invalid("assertion is for another app")
	}

	return binary.BigEndian.Uint32(assertion.AuthData[counterOffset:]), nil
}

func (v *Verifier) verifyChain(chain [][]byte) (*x509.Certificate, error) {
	intermediates := x509.NewCertPool()

	var certificate *x509.Certificate

	for i, der := range chain {
		parsed, err := x509.ParseCertificate(der)
		if err != nil {
			return nil, invalid("certificate %d: %v", i, err)
		}

		if i == 0 {
			certificate = parsed
		} else {
			intermediates.AddCert(parsed)
		}
	}

	_, err := certificate.Verify(x509.VerifyOptions{
		Roots:         v.roots,
		Intermediates: intermediates,
		KeyUsages:     []x509.ExtKeyUsage{x509.ExtKeyUsageAny},
	})
	if err != nil {
		return nil, invalid("certificate chain: %v", err)
	}

	return certificate, nil
}

func certificateNonce(certificate *x509.Certificate) ([]byte, error) {
	for _, extension := range certificate.Extensions {
		if !extension.Id.Equal(nonceExtension) {
			continue
		}

		var value struct {
			Nonce []byte `asn1:"tag:1,explicit"`
		}
		if _, err := asn1.Unmarshal(extension.Value, &value); err != nil {
			return nil, invalid("nonce extension: %v", err)
		}

		return value.Nonce, nil
	}

	return nil, invalid("certificate has no nonce")
}

// credentialID returns nil when the data is shorter than it says.
func credentialID(authData []byte) []byte {
	end := credentialIDOffset + int(binary.BigEndian.Uint16(authData[credentialIDOffset-2:]))
	if end > len(authData) {
		return nil
	}

	return authData[credentialIDOffset:end]
}

func invalid(format string, args ...any) error {
	return fmt.Errorf("%w: %s", ErrInvalid, fmt.Sprintf(format, args...))
}
