package protocol

import (
	"bytes"
	"encoding/json"
	"errors"
	"fmt"
	"unicode/utf8"
)

// Envelope is any message: a request, a response, or a notification.
type Envelope struct {
	JSONRPC string          `json:"jsonrpc"`
	ID      *int64          `json:"id,omitempty"`
	Method  string          `json:"method,omitempty"`
	Params  json.RawMessage `json:"params,omitempty"`
	Result  json.RawMessage `json:"result,omitempty"`
	Error   *Error          `json:"error,omitempty"`
}

// ErrMalformed is returned for a body that isn't one JSON object of valid Unicode. The connection
// it came on is closed without an answer.
var ErrMalformed = errors.New("malformed message")

// EncodeResult writes an answer. It has the envelope around the result without reading the result again,
// which encoding an Envelope does, and which takes most of the time that a large piece of a text does.
func EncodeResult(id int64, result any) ([]byte, error) {
	var body bytes.Buffer
	fmt.Fprintf(&body, `{"jsonrpc":"2.0","id":%d,"result":`, id)
	encoder := json.NewEncoder(&body)
	encoder.SetEscapeHTML(false)
	if err := encoder.Encode(result); err != nil {
		return nil, fmt.Errorf("encoding an answer: %w", err)
	}
	body.WriteByte('}')
	return body.Bytes(), nil
}

// DecodeEnvelope reads a message's outer part, and leaves its parameters unread.
func DecodeEnvelope(body []byte) (Envelope, error) {
	var envelope Envelope
	if !utf8.Valid(body) || hasLoneSurrogate(body) {
		return envelope, fmt.Errorf("%w: not Unicode", ErrMalformed)
	}
	if trimmed := bytes.TrimLeft(body, " \t\r\n"); len(trimmed) == 0 || trimmed[0] != '{' {
		return envelope, fmt.Errorf("%w: not an object", ErrMalformed)
	}
	if err := json.Unmarshal(body, &envelope); err != nil {
		return envelope, fmt.Errorf("%w: %w", ErrMalformed, err)
	}
	return envelope, nil
}

// encoding/json quietly replaces an escaped surrogate that has no partner, which would change a
// file's text.
func hasLoneSurrogate(body []byte) bool {
	wantsLow := false
	for i := 0; i < len(body); i++ {
		if body[i] != '\\' || i+1 >= len(body) {
			if wantsLow {
				return true
			}
			continue
		}
		i++
		if body[i] != 'u' || i+4 >= len(body) {
			if wantsLow {
				return true
			}
			continue
		}
		unit := hexUnit(body[i+1 : i+5])
		i += 4
		isLow := unit >= 0xDC00 && unit <= 0xDFFF
		if isLow != wantsLow {
			return true
		}
		wantsLow = unit >= 0xD800 && unit <= 0xDBFF
	}
	return wantsLow
}

func hexUnit(digits []byte) int {
	unit := 0
	for _, digit := range digits {
		unit <<= 4
		switch {
		case digit >= '0' && digit <= '9':
			unit |= int(digit - '0')
		case digit >= 'a' && digit <= 'f':
			unit |= int(digit-'a') + 10
		case digit >= 'A' && digit <= 'F':
			unit |= int(digit-'A') + 10
		}
	}
	return unit
}

// IsRefused reports whether it's an answer that holds an error.
func (e Envelope) IsRefused() bool {
	return e.Error != nil
}
