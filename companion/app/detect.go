package app

import (
	"errors"
	"os"
	"path/filepath"
)

func Detect() []string {
	var bases []string
	for _, env := range []string{"ProgramFiles(x86)", "ProgramFiles"} {
		if v := os.Getenv(env); v != "" {
			bases = append(bases, v)
		}
	}
	for d := 'C'; d <= 'Z'; d++ {
		root := string(d) + `:\`
		bases = append(bases, root, filepath.Join(root, "Games"), filepath.Join(root, "Program Files (x86)"),
			filepath.Join(root, "Program Files"))
	}
	return detectIn(bases)
}

func detectIn(bases []string) []string {
	seen := map[string]bool{}
	var out []string
	for _, base := range bases {
		dir := filepath.Join(base, "World of Warcraft", "_forever_")
		key := filepath.Clean(dir)
		if seen[key] {
			continue
		}
		seen[key] = true
		if Installed(dir) {
			out = append(out, dir)
		}
	}
	return out
}

func Installed(wow string) bool {
	info, err := os.Stat(filepath.Join(wow, "Interface", "AddOns", "GHOST"))
	return err == nil && info.IsDir()
}

var (
	ErrNotGame  = errors.New("this is not a game folder: it has no WTF and Interface\\AddOns folders")
	ErrNoGhost  = errors.New("GHOST is not installed in this game's Interface\\AddOns folder")
	ErrNotFound = errors.New("folder not found")
)

func Resolve(picked string) (string, error) {
	picked = filepath.Clean(picked)
	if _, err := os.Stat(picked); err != nil {
		return "", ErrNotFound
	}
	for _, dir := range []string{picked, filepath.Join(picked, "_forever_")} {
		if !isDir(filepath.Join(dir, "WTF")) || !isDir(filepath.Join(dir, "Interface", "AddOns")) {
			continue
		}
		if !Installed(dir) {
			return "", ErrNoGhost
		}
		return dir, nil
	}
	return "", ErrNotGame
}

func isDir(p string) bool {
	info, err := os.Stat(p)
	return err == nil && info.IsDir()
}
