package protocol

import (
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/sha256"
	"encoding/base64"
	"strings"
)

// KeyHash is the hash a device pins: the SHA-256 of a public key's uncompressed X9.63 form.
func KeyHash(publicKey []byte) string {
	hash := sha256.Sum256(publicKey)
	return base64.StdEncoding.EncodeToString(hash[:])
}

// SignInText is what a device signs to sign in.
func SignInText(keyHash, deviceID, nonce string) []byte {
	return []byte(strings.Join([]string{"transom-sign-in-v1", keyHash, deviceID, nonce}, "\n"))
}

// VerifySignIn reports whether a device's key made the signature.
func VerifySignIn(publicKey, signInText, signature []byte) bool {
	key, err := ecdsa.ParseUncompressedPublicKey(elliptic.P256(), publicKey)
	if err != nil {
		return false
	}
	hash := sha256.Sum256(signInText)
	return ecdsa.VerifyASN1(key, hash[:], signature)
}
