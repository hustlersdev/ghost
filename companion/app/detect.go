package app

import (
	"os"
	"path/filepath"
)

// Detect looks for WoW: Forever where Battle.net installs it, on every drive, and returns the first game folder
// that has GHOST installed, or "" when there is none. The game folder is the one holding WTF and Interface.
func Detect() string {
	var bases []string
	for _, env := range []string{"ProgramFiles(x86)", "ProgramFiles"} {
		if v := os.Getenv(env); v != "" {
			bases = append(bases, v)
		}
	}
	for d := 'C'; d <= 'Z'; d++ {
		root := string(d) + `:\`
		bases = append(bases, root, filepath.Join(root, "Games"), filepath.Join(root, "Program Files (x86)"))
	}
	return detectIn(bases)
}

func detectIn(bases []string) string {
	seen := map[string]bool{}
	for _, base := range bases {
		dir := filepath.Join(base, "World of Warcraft", "_forever_")
		if seen[dir] {
			continue
		}
		seen[dir] = true
		if Installed(dir) {
			return dir
		}
	}
	return ""
}

// Installed reports whether GHOST is installed in a game folder.
func Installed(wow string) bool {
	info, err := os.Stat(filepath.Join(wow, "Interface", "AddOns", "GHOST"))
	return err == nil && info.IsDir()
}
