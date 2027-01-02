package updating

import (
	"bytes"
	"crypto/ed25519"
	"encoding/base64"
	"encoding/xml"
	"errors"
	"fmt"
	"regexp"
	"strconv"
	"strings"
)

var (
	errFeedSignature     = errors.New("the list of releases isn't signed by Transom's update key, so nothing was installed")
	errDownloadSignature = errors.New("the download isn't signed by Transom's update key, so it wasn't installed")
	errPublicKey         = errors.New("this copy has no usable update key")
)

// release is one version in the feed, with its download for this computer's processor.
type release struct {
	version   string
	url       string
	length    int64
	signature string
}

// feed is in Sparkle's format, as the Mac app's is, with a download for each processor in an item.
type feed struct {
	Items []struct {
		Version    string `xml:"http://www.andymatuschak.org/xml-namespaces/sparkle version"`
		Enclosures []struct {
			URL       string `xml:"url,attr"`
			Length    int64  `xml:"length,attr"`
			System    string `xml:"http://www.andymatuschak.org/xml-namespaces/sparkle os,attr"`
			Signature string `xml:"http://www.andymatuschak.org/xml-namespaces/sparkle edSignature,attr"`
		} `xml:"enclosure"`
	} `xml:"channel>item"`
}

// signaturePrefix starts the comment at a feed's end that Sparkle's sign_update puts its signature in.
// The signature covers everything before it.
const signaturePrefix = "<!-- sparkle-signatures:\n"

var signatureLine = regexp.MustCompile(`(?m)^edSignature: (\S+)$`)

// signedPart is the part of a feed that its signature covers, once that's been checked.
func signedPart(data []byte, publicKey string) ([]byte, error) {
	at := bytes.LastIndex(data, []byte(signaturePrefix))
	if at < 0 {
		return nil, errFeedSignature
	}
	signature := signatureLine.FindSubmatch(data[at:])
	if signature == nil {
		return nil, errFeedSignature
	}
	if err := verify(data[:at], string(signature[1]), publicKey, errFeedSignature); err != nil {
		return nil, err
	}
	return data[:at], nil
}

func verify(data []byte, signature, publicKey string, refusal error) error {
	key, err := base64.StdEncoding.DecodeString(publicKey)
	if err != nil || len(key) != ed25519.PublicKeySize {
		return errPublicKey
	}
	decoded, err := base64.StdEncoding.DecodeString(signature)
	if err != nil || !ed25519.Verify(key, data, decoded) {
		return refusal
	}
	return nil
}

// newestRelease is the newest one past current for the processor, or nil when there is none.
func newestRelease(data []byte, processor, current string) (*release, error) {
	var listed feed
	if err := xml.Unmarshal(data, &listed); err != nil {
		return nil, fmt.Errorf("reading the list of releases: %w", err)
	}
	var newest *release
	for _, item := range listed.Items {
		if !isRelease(item.Version) || !isNewer(item.Version, current) || (newest != nil && !isNewer(item.Version, newest.version)) {
			continue
		}
		for _, download := range item.Enclosures {
			if download.System == "linux-"+processor {
				newest = &release{version: item.Version, url: download.URL, length: download.Length, signature: download.Signature}
			}
		}
	}
	return newest, nil
}

var releaseVersion = regexp.MustCompile(`^\d{4}\.\d{1,6}(\.\d{1,6})?$`)

// isRelease tells a release, such as 2027.1 or 2027.1.2, from what's built in between, such as
// 2027.1-3-gabc1234.
func isRelease(version string) bool {
	return releaseVersion.MatchString(version)
}

// isNewer compares two releases.
func isNewer(version, than string) bool {
	left, right := strings.Split(version, "."), strings.Split(than, ".")
	for i := range max(len(left), len(right)) {
		if l, r := number(left, i), number(right, i); l != r {
			return l > r
		}
	}
	return false
}

func number(parts []string, index int) int {
	if index >= len(parts) {
		return 0
	}
	value, _ := strconv.Atoi(parts[index])
	return value
}
