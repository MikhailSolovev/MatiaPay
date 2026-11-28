// Package appattesttest plays Apple and an iPhone in tests: it issues the attestations and
// assertions that an appattest.Verifier built on its Roots accepts.
package appattesttest

import (
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/rand"
	"crypto/sha256"
	"crypto/x509"
	"crypto/x509/pkix"
	"encoding/asn1"
	"encoding/base64"
	"encoding/binary"
	"math/big"
	"time"

	"github.com/fxamacker/cbor/v2"
)

// Apple is a stand-in for Apple's App Attest service, with its own root CA.
type Apple struct {
	root            *x509.Certificate
	intermediate    *x509.Certificate
	intermediateKey *ecdsa.PrivateKey
}

// Device is an iPhone with one App Attest key. Change the exported fields to make it misbehave.
type Device struct {
	// KeyID is what generateKey returns to the app.
	KeyID string
	AppID string
	// AAGUID names the App Attest environment: development unless changed.
	AAGUID []byte
	// Counter is the counter of the last assertion.
	Counter uint32

	apple *Apple
	key   *ecdsa.PrivateKey
}

func NewApple() *Apple {
	rootKey := newKey()
	root := newCertificate(&x509.Certificate{
		Subject: pkix.Name{CommonName: "Test App Attestation Root CA"}, IsCA: true,
	}, nil, &rootKey.PublicKey, rootKey)

	intermediateKey := newKey()
	intermediate := newCertificate(&x509.Certificate{
		Subject: pkix.Name{CommonName: "Test App Attestation CA 1"}, IsCA: true,
	}, root, &intermediateKey.PublicKey, rootKey)

	return &Apple{root: root, intermediate: intermediate, intermediateKey: intermediateKey}
}

// Roots is what the verifier under test must trust instead of Apple's root.
func (a *Apple) Roots() *x509.CertPool {
	roots := x509.NewCertPool()
	roots.AddCert(a.root)

	return roots
}

// NewDevice returns a device with a fresh key for the app, in the development environment.
func (a *Apple) NewDevice(appID string) *Device {
	key := newKey()
	keyID := sha256.Sum256(must(key.PublicKey.Bytes()))

	return &Device{
		KeyID:  base64.StdEncoding.EncodeToString(keyID[:]),
		AppID:  appID,
		AAGUID: []byte("appattestdevelop"),
		apple:  a,
		key:    key,
	}
}

// Attest is DCAppAttestService.attestKey: the attestation object for the device's key.
func (d *Device) Attest(clientDataHash []byte) []byte {
	keyID := must(base64.StdEncoding.DecodeString(d.KeyID))

	authData := d.authData()
	authData = append(authData, d.AAGUID...)
	authData = binary.BigEndian.AppendUint16(authData, uint16(len(keyID)))
	authData = append(authData, keyID...)

	nonce := sha256.Sum256(append(authData[:len(authData):len(authData)], clientDataHash...))
	certificate := newCertificate(&x509.Certificate{
		Subject: pkix.Name{CommonName: d.KeyID},
		ExtraExtensions: []pkix.Extension{{
			Id: asn1.ObjectIdentifier{1, 2, 840, 113635, 100, 8, 2},
			Value: must(asn1.Marshal(struct {
				Nonce []byte `asn1:"tag:1,explicit"`
			}{nonce[:]})),
		}},
	}, d.apple.intermediate, &d.key.PublicKey, d.apple.intermediateKey)

	return must(cbor.Marshal(map[string]any{
		"fmt":      "apple-appattest",
		"attStmt":  map[string]any{"x5c": [][]byte{certificate.Raw, d.apple.intermediate.Raw}, "receipt": []byte{}},
		"authData": authData,
	}))
}

// Assert is DCAppAttestService.generateAssertion: it moves the counter on and signs.
func (d *Device) Assert(clientDataHash []byte) []byte {
	d.Counter++

	authData := d.authData()
	nonce := sha256.Sum256(append(authData[:len(authData):len(authData)], clientDataHash...))
	digest := sha256.Sum256(nonce[:])

	return must(cbor.Marshal(map[string]any{
		"signature":         must(ecdsa.SignASN1(rand.Reader, d.key, digest[:])),
		"authenticatorData": authData,
	}))
}

// authData is rpIdHash | flags | counter.
func (d *Device) authData() []byte {
	appIDHash := sha256.Sum256([]byte(d.AppID))

	return binary.BigEndian.AppendUint32(append(appIDHash[:], 0), d.Counter)
}

func newKey() *ecdsa.PrivateKey {
	return must(ecdsa.GenerateKey(elliptic.P256(), rand.Reader))
}

// newCertificate signs the template with the parent's key; a nil parent makes it self-signed.
func newCertificate(template, parent *x509.Certificate, key *ecdsa.PublicKey, parentKey *ecdsa.PrivateKey) *x509.Certificate {
	template.SerialNumber = must(rand.Int(rand.Reader, big.NewInt(1<<62)))
	template.NotBefore = time.Now().Add(-time.Hour)
	template.NotAfter = time.Now().Add(time.Hour)
	template.BasicConstraintsValid = true

	if template.IsCA {
		template.KeyUsage = x509.KeyUsageCertSign
	}

	if parent == nil {
		parent = template
	}

	return must(x509.ParseCertificate(must(x509.CreateCertificate(rand.Reader, template, parent, key, parentKey))))
}

func must[T any](value T, err error) T {
	if err != nil {
		panic(err)
	}

	return value
}
