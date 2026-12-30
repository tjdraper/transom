package rope

import (
	"encoding/json"
	"fmt"
	"io"
)

// writtenAtOnce is a balance between how often the system is asked and how much is copied.
const writtenAtOnce = 1 << 20

// WriteTo writes all of the text.
func (r Rope) WriteTo(w io.Writer) (int64, error) {
	written := int64(0)
	buffer := make([]byte, 0, min(writtenAtOnce, r.Size()))
	for at := int64(0); at < r.Size(); {
		buffer = buffer[:min(int64(cap(buffer)), r.Size()-at)]
		// It ends before the text does, so there's nothing to go wrong.
		_, _ = r.ReadAt(buffer, at)
		at += int64(len(buffer))
		count, err := w.Write(buffer)
		written += int64(count)
		if err != nil {
			return written, err //nolint:wrapcheck // It's the writer's own.
		}
	}
	return written, nil
}

// ReadAt reads some of the text, as io.ReaderAt says.
func (r Rope) ReadAt(buffer []byte, at int64) (int, error) {
	read := 0
	for read < len(buffer) && at < r.Size() {
		n, inLeaf := r.find(at)
		count := copy(buffer[read:], n.text[inLeaf:])
		read += count
		at += int64(count)
	}
	if read < len(buffer) {
		return read, io.EOF
	}
	return read, nil
}

// MarshalJSON writes the text as a string.
func (r Rope) MarshalJSON() ([]byte, error) {
	body, err := json.Marshal(r.String())
	if err != nil {
		return nil, fmt.Errorf("encoding a text: %w", err)
	}
	return body, nil
}

// UnmarshalJSON reads one.
func (r *Rope) UnmarshalJSON(body []byte) error {
	var text string
	if err := json.Unmarshal(body, &text); err != nil {
		return fmt.Errorf("decoding a text: %w", err)
	}
	*r = New(text)
	return nil
}
