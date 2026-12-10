//go:build !windows

// Package tray shows the companion in the Windows notification area. Elsewhere it is not available, and the
// companion runs in a console instead.
package tray

import "errors"

// Options says what the menu does.
type Options struct {
	Folder string
	Setup  func()
	Status <-chan string
}

// Run is only available on Windows.
func Run(Options) error { return errors.New("tray: only on Windows; use run") }

// Autostart is only available on Windows.
func Autostart() bool { return false }

// SetAutostart is only available on Windows.
func SetAutostart(bool) error { return errors.New("tray: only on Windows") }
