package rope

// Source is a text that's kept somewhere by itself, so that others can be kept as what they took from it.
type Source struct {
	// It can't be empty, since two empty ones can have the same address.
	_ byte
}

// From is the same text, all of it taken from source.
func (r Rope) From(source *Source) Rope {
	return Rope{root: taken(r.root, source, 0)}
}

func taken(n *node, source *Source, at int64) *node {
	if n == nil {
		return nil
	}
	same := *n
	same.source, same.at = source, at
	if n.height > 1 {
		same.left, same.right = taken(n.left, source, at), taken(n.right, source, at+n.left.size)
	}
	return &same
}

// Part is some of a text: Size bytes of its source from At on, or a text of its own.
type Part struct {
	At   int64  `json:"at"`
	Size int64  `json:"size,omitempty"`
	Text string `json:"text,omitempty"`
}

// Parts are what a text is made of.
func (r Rope) Parts(source *Source) []Part {
	var parts []Part
	var walk func(n *node)
	walk = func(n *node) {
		if n == nil {
			return
		}
		last := len(parts) - 1
		switch {
		case n.source == source && source != nil:
			if last >= 0 && parts[last].Text == "" && parts[last].At+parts[last].Size == n.at {
				parts[last].Size += n.size
			} else {
				parts = append(parts, Part{At: n.at, Size: n.size})
			}
		case n.height > 1:
			walk(n.left)
			walk(n.right)
		default:
			parts = append(parts, Part{Text: n.text})
		}
	}
	walk(r.root)
	return parts
}

// OfParts puts a text back together, and reports false when the parts don't fit the source's text.
func OfParts(parts []Part, source Rope) (Rope, bool) {
	var text Rope
	for _, part := range parts {
		if part.Text != "" {
			text = text.Append(New(part.Text))
			continue
		}
		if part.At < 0 || part.Size < 0 || part.At > source.Size()-part.Size {
			return Rope{}, false
		}
		text = text.Append(source.Slice(part.At, part.At+part.Size))
	}
	return text, true
}

// NewSize is how much of the text isn't from source.
func (r Rope) NewSize(source *Source) int64 {
	var size func(n *node) int64
	size = func(n *node) int64 {
		switch {
		case n == nil || (source != nil && n.source == source):
			return 0
		case n.height > 1:
			return size(n.left) + size(n.right)
		default:
			return n.size
		}
	}
	return size(r.root)
}
