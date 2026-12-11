package luasv

import (
	"errors"
	"fmt"
	"math"
	"sort"
	"strconv"
	"strings"
)

// Write renders one global assignment, name = value, as Lua the game will run.
//
// The game executes the file, so Write is the one place that decides what reaches it, and it emits nothing but
// the assignment and literal tables, strings, numbers and booleans. Strings are always double-quoted, with the
// quote, the backslash and every control byte written as a three-digit escape, so no input can end the string,
// start a comment or call anything. Values are built from typed data, never from text received elsewhere.
func Write(name string, value any) ([]byte, error) {
	if !validName(name) {
		return nil, fmt.Errorf("luasv: bad global name %q", name)
	}
	var b strings.Builder
	b.WriteString(name)
	b.WriteString(" = ")
	if err := writeValue(&b, value, 0); err != nil {
		return nil, err
	}
	b.WriteString("\n")
	return []byte(b.String()), nil
}

func validName(s string) bool {
	if s == "" || !isAlpha(s[0]) {
		return false
	}
	for i := 0; i < len(s); i++ {
		if !isAlpha(s[i]) && !isDigit(s[i]) {
			return false
		}
	}
	return true
}

func writeValue(b *strings.Builder, v any, depth int) error {
	if depth > MaxDepth {
		return errors.New("luasv: value nested too deep")
	}
	switch x := v.(type) {
	case nil:
		b.WriteString("nil")
	case bool:
		b.WriteString(strconv.FormatBool(x))
	case string:
		Quote(b, x)
	case int:
		b.WriteString(strconv.Itoa(x))
	case int64:
		b.WriteString(strconv.FormatInt(x, 10))
	case float64:
		if math.IsNaN(x) || math.IsInf(x, 0) {
			return errors.New("luasv: NaN and infinity are not written")
		}
		if x == math.Trunc(x) && math.Abs(x) < 1e15 {
			b.WriteString(strconv.FormatInt(int64(x), 10))
		} else {
			b.WriteString(strconv.FormatFloat(x, 'g', 17, 64))
		}
	case map[string]any:
		keys := make([]string, 0, len(x))
		for k := range x {
			keys = append(keys, k)
		}
		sort.Strings(keys)
		b.WriteString("{")
		for _, k := range keys {
			b.WriteString("[")
			Quote(b, k)
			b.WriteString("]=")
			if err := writeValue(b, x[k], depth+1); err != nil {
				return err
			}
			b.WriteString(",")
		}
		b.WriteString("}")
	case []any:
		b.WriteString("{")
		for _, item := range x {
			if err := writeValue(b, item, depth+1); err != nil {
				return err
			}
			b.WriteString(",")
		}
		b.WriteString("}")
	default:
		return fmt.Errorf("luasv: cannot write %T", v)
	}
	return nil
}

// Quote writes s as a double-quoted Lua string that reads back byte for byte.
func Quote(b *strings.Builder, s string) {
	b.WriteByte('"')
	for i := 0; i < len(s); i++ {
		c := s[i]
		if c == '"' || c == '\\' || c < 0x20 || c == 0x7f {
			fmt.Fprintf(b, "\\%03d", c)
			continue
		}
		b.WriteByte(c)
	}
	b.WriteByte('"')
}
