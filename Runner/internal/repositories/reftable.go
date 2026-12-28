package repositories

import (
	"encoding/binary"
	"encoding/hex"
	"errors"
	"os"
	"path/filepath"
	"strings"
)

// largestTable is far more than the references of the largest repositories take.
const largestTable = 256 << 20

// tableTries is for Git replacing the tables while they're read.
const tableTries = 5

// inTables looks in a repository that keeps its references in the reftable format:
// https://git-scm.com/docs/reftable
func (r Repository) inTables(name string) (reference, bool, error) {
	base := r.Common
	if name == "HEAD" {
		base = r.Own
	}
	folder := filepath.Join(base, "reftable")
	var err error
	for range tableTries {
		var list []byte
		if list, err = ReadSmall(filepath.Join(folder, "tables.list")); err != nil {
			return reference{}, false, err
		}
		var found reference
		var isThere bool
		found, isThere, err = inTableStack(folder, strings.Fields(string(list)), name)
		if !errors.Is(err, os.ErrNotExist) {
			return found, isThere, err
		}
	}
	return reference{}, false, err
}

// inTableStack takes the newest table that has the name. One can say that it was deleted.
func inTableStack(folder string, tables []string, name string) (reference, bool, error) {
	for i := len(tables) - 1; i >= 0; i-- {
		if filepath.Base(tables[i]) != tables[i] {
			return reference{}, false, errUnreadable
		}
		table, err := readUpTo(filepath.Join(folder, tables[i]), 0, largestTable)
		if err != nil {
			return reference{}, false, err
		}
		found, isThere, err := inTable(table, name)
		if err != nil {
			return reference{}, false, err
		}
		if isThere {
			return found, found != reference{}, nil
		}
	}
	return reference{}, false, nil
}

// inTable goes through the blocks of references, which come first. A deleted one is there, and empty.
func inTable(table []byte, name string) (reference, bool, error) {
	if len(table) < 28 || string(table[:4]) != "REFT" {
		return reference{}, false, errUnreadable
	}
	header, idSize := 24, 20
	switch table[4] {
	case 1:
	case 2:
		header = 28
		if string(table[24:28]) == "s256" {
			idSize = 32
		}
	default:
		return reference{}, false, errUnreadable
	}
	blockSize := uint24(table[5:])
	for start := 0; ; {
		// The first block's length counts the file's header too.
		at := start
		if start == 0 {
			at = header
		}
		if at+4 > len(table) || table[at] != 'r' {
			return reference{}, false, nil
		}
		end := start + uint24(table[at+1:])
		if end > len(table) || end < at+6 {
			return reference{}, false, errUnreadable
		}
		restarts := int(binary.BigEndian.Uint16(table[end-2:]))
		last := end - 2 - 3*restarts
		if last < at+4 {
			return reference{}, false, errUnreadable
		}
		found, isThere, err := inBlock(table[at+4:last], name, idSize)
		if err != nil || isThere {
			return found, isThere, err
		}
		if blockSize == 0 {
			start = end
		} else {
			start += blockSize * ((end - start + blockSize - 1) / blockSize)
		}
	}
}

func uint24(bytes []byte) int {
	return int(bytes[0])<<16 | int(bytes[1])<<8 | int(bytes[2])
}

const (
	deleted = iota
	oneID
	twoIDs
	leadsTo
)

func inBlock(block []byte, name string, idSize int) (reference, bool, error) {
	records := records{rest: block}
	key := ""
	for len(records.rest) > 0 && !records.isBad {
		shared := records.number()
		length := records.number()
		if shared > len(key) {
			return reference{}, false, errUnreadable
		}
		key = key[:shared] + string(records.take(length>>3))
		records.number() // When it was last changed.
		var found reference
		switch length & 7 {
		case deleted:
		case oneID:
			found.commit = hex.EncodeToString(records.take(idSize))
		case twoIDs:
			found.commit = hex.EncodeToString(records.take(idSize))
			records.take(idSize)
		case leadsTo:
			found.name = string(records.take(records.number()))
		default:
			return reference{}, false, errUnreadable
		}
		if key == name && !records.isBad {
			return found, true, nil
		}
	}
	if records.isBad {
		return reference{}, false, errUnreadable
	}
	return reference{}, false, nil
}

// records reads what's in a block, and goes bad instead of past its end.
type records struct {
	rest  []byte
	isBad bool
}

func (r *records) take(count int) []byte {
	if count < 0 || count > len(r.rest) {
		r.isBad, r.rest = true, nil
		return nil
	}
	taken := r.rest[:count]
	r.rest = r.rest[count:]
	return taken
}

func (r *records) number() int {
	value := 0
	for i := range 9 {
		next := r.take(1)
		if next == nil {
			return 0
		}
		if i > 0 {
			value++
		}
		value = value<<7 | int(next[0]&0x7F)
		if next[0]&0x80 == 0 {
			return value
		}
	}
	r.isBad, r.rest = true, nil
	return 0
}
