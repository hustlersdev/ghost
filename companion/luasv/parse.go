// Package luasv reads and writes the small part of Lua that the game uses for saved files.
//
// The game writes SavedVariables as plain assignments of literal tables, strings, numbers and booleans. Parse
// reads exactly that and nothing more: it never runs Lua, so a damaged or hostile file can only fail to parse.
package luasv

import (
	"errors"
	"fmt"
	"math"
	"strconv"
)

// MaxSize and MaxDepth bound what Parse accepts, so a damaged file cannot exhaust memory or the stack.
const (
	MaxSize  = 64 << 20
	MaxDepth = 64
)

// Table is a Lua table. Keys are strings or numbers; array items written without a key are numbered from 1.
type Table struct {
	Str map[string]any
	Num map[float64]any
}

// NewTable returns an empty table.
func NewTable() *Table { return &Table{Str: map[string]any{}, Num: map[float64]any{}} }

// Get returns the value under a string key, or nil.
func (t *Table) Get(key string) any {
	if t == nil {
		return nil
	}
	return t.Str[key]
}

// Index returns the value under a number key, or nil.
func (t *Table) Index(i float64) any {
	if t == nil {
		return nil
	}
	return t.Num[i]
}

// Len is the length of the array part: the count of keys 1, 2, 3 ... with no gap.
func (t *Table) Len() int {
	if t == nil {
		return 0
	}
	n := 0
	for {
		if _, ok := t.Num[float64(n+1)]; !ok {
			return n
		}
		n++
	}
}

// Parse reads a saved file and returns its global assignments. Values are nil, bool, float64, string or *Table.
func Parse(src []byte) (map[string]any, error) {
	if len(src) > MaxSize {
		return nil, errors.New("luasv: file too large")
	}
	p := &parser{src: src}
	out := map[string]any{}
	for {
		p.space()
		if p.eof() {
			return out, nil
		}
		name, err := p.name()
		if err != nil {
			return nil, err
		}
		p.space()
		if !p.take('=') {
			return nil, p.fail("expected '='")
		}
		v, err := p.value(0)
		if err != nil {
			return nil, err
		}
		out[name] = v
	}
}

type parser struct {
	src []byte
	pos int
}

func (p *parser) eof() bool { return p.pos >= len(p.src) }

func (p *parser) peek() byte {
	if p.eof() {
		return 0
	}
	return p.src[p.pos]
}

func (p *parser) take(c byte) bool {
	if p.peek() == c && !p.eof() {
		p.pos++
		return true
	}
	return false
}

func (p *parser) fail(msg string) error {
	line := 1
	for _, c := range p.src[:min(p.pos, len(p.src))] {
		if c == '\n' {
			line++
		}
	}
	return fmt.Errorf("luasv: line %d: %s", line, msg)
}

// space skips white space and line comments. The game writes "-- [1]" after array items.
func (p *parser) space() {
	for !p.eof() {
		c := p.src[p.pos]
		switch {
		case c == ' ' || c == '\t' || c == '\r' || c == '\n':
			p.pos++
		case c == '-' && p.pos+1 < len(p.src) && p.src[p.pos+1] == '-':
			for !p.eof() && p.src[p.pos] != '\n' {
				p.pos++
			}
		default:
			return
		}
	}
}

func isAlpha(c byte) bool { return c == '_' || (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') }
func isDigit(c byte) bool { return c >= '0' && c <= '9' }

func (p *parser) name() (string, error) {
	start := p.pos
	if !isAlpha(p.peek()) {
		return "", p.fail("expected a name")
	}
	for !p.eof() && (isAlpha(p.peek()) || isDigit(p.peek())) {
		p.pos++
	}
	return string(p.src[start:p.pos]), nil
}

func (p *parser) value(depth int) (any, error) {
	p.space()
	c := p.peek()
	switch {
	case c == '{':
		return p.table(depth + 1)
	case c == '"' || c == '\'':
		return p.str()
	case c == '-' || c == '.' || isDigit(c):
		return p.number()
	case isAlpha(c):
		word, _ := p.name()
		switch word {
		case "nil":
			return nil, nil
		case "true":
			return true, nil
		case "false":
			return false, nil
		case "inf":
			return math.Inf(1), nil
		case "nan":
			return math.NaN(), nil
		}
		return nil, p.fail("unexpected name " + strconv.Quote(word))
	}
	return nil, p.fail("expected a value")
}

func (p *parser) table(depth int) (*Table, error) {
	if depth > MaxDepth {
		return nil, p.fail("tables nested too deep")
	}
	p.pos++ // {
	t := NewTable()
	next := 1.0
	for {
		p.space()
		if p.take('}') {
			return t, nil
		}
		var key any
		if p.peek() == '[' {
			p.pos++
			k, err := p.value(depth)
			if err != nil {
				return nil, err
			}
			p.space()
			if !p.take(']') {
				return nil, p.fail("expected ']'")
			}
			p.space()
			if !p.take('=') {
				return nil, p.fail("expected '='")
			}
			key = k
		} else if isAlpha(p.peek()) {
			save := p.pos
			word, _ := p.name()
			p.space()
			if p.take('=') {
				key = word
			} else {
				p.pos = save
			}
		}
		v, err := p.value(depth)
		if err != nil {
			return nil, err
		}
		switch k := key.(type) {
		case nil:
			t.Num[next] = v
			next++
		case string:
			t.Str[k] = v
		case float64:
			t.Num[k] = v
		default:
			return nil, p.fail("table keys must be strings or numbers")
		}
		p.space()
		if !p.take(',') && !p.take(';') {
			p.space()
			if !p.take('}') {
				return nil, p.fail("expected ',' or '}'")
			}
			return t, nil
		}
	}
}

func (p *parser) number() (float64, error) {
	start := p.pos
	if p.peek() == '-' {
		p.pos++
	}
	if p.peek() == '0' && p.pos+1 < len(p.src) && (p.src[p.pos+1] == 'x' || p.src[p.pos+1] == 'X') {
		p.pos += 2
		hs := p.pos
		for !p.eof() && isHex(p.peek()) {
			p.pos++
		}
		n, err := strconv.ParseUint(string(p.src[hs:p.pos]), 16, 64)
		if err != nil {
			return 0, p.fail("bad hex number")
		}
		if p.src[start] == '-' {
			return -float64(n), nil
		}
		return float64(n), nil
	}
	for !p.eof() {
		c := p.peek()
		if isDigit(c) || c == '.' || c == 'e' || c == 'E' ||
			((c == '+' || c == '-') && (p.src[p.pos-1] == 'e' || p.src[p.pos-1] == 'E')) {
			p.pos++
			continue
		}
		break
	}
	text := string(p.src[start:p.pos])
	// A Windows build writes infinity and not-a-number as 1.#INF, -1.#IND and the like; other builds write
	// inf, -inf and nan. Both read as infinity or NaN rather than failing the whole file.
	if p.peek() == '#' || (text == "-" && isAlpha(p.peek())) {
		p.take('#')
		word, _ := p.name()
		switch {
		case word == "INF" || word == "inf":
			if p.src[start] == '-' {
				return math.Inf(-1), nil
			}
			return math.Inf(1), nil
		case word != "":
			return math.NaN(), nil
		}
		return 0, p.fail("bad number")
	}
	n, err := strconv.ParseFloat(text, 64)
	if err != nil {
		return 0, p.fail("bad number " + strconv.Quote(text))
	}
	return n, nil
}

func isHex(c byte) bool { return isDigit(c) || (c >= 'a' && c <= 'f') || (c >= 'A' && c <= 'F') }

func (p *parser) str() (string, error) {
	quote := p.src[p.pos]
	p.pos++
	var out []byte
	for {
		if p.eof() {
			return "", p.fail("unfinished string")
		}
		c := p.src[p.pos]
		p.pos++
		switch {
		case c == quote:
			return string(out), nil
		case c == '\n':
			return "", p.fail("line break in string")
		case c != '\\':
			out = append(out, c)
			continue
		}
		if p.eof() {
			return "", p.fail("unfinished escape")
		}
		e := p.src[p.pos]
		p.pos++
		switch e {
		case 'n':
			out = append(out, '\n')
		case 't':
			out = append(out, '\t')
		case 'r':
			out = append(out, '\r')
		case 'a':
			out = append(out, '\a')
		case 'b':
			out = append(out, '\b')
		case 'f':
			out = append(out, '\f')
		case 'v':
			out = append(out, '\v')
		case '\\', '"', '\'':
			out = append(out, e)
		case '\n':
			out = append(out, '\n')
		case '\r':
			out = append(out, '\n')
			p.take('\n')
		default:
			if !isDigit(e) {
				return "", p.fail("bad escape")
			}
			n := int(e - '0')
			for i := 0; i < 2 && isDigit(p.peek()); i++ {
				n = n*10 + int(p.src[p.pos]-'0')
				p.pos++
			}
			if n > 255 {
				return "", p.fail("escape out of range")
			}
			out = append(out, byte(n))
		}
	}
}
