//go:build !windows

package tray

import "errors"

type Options struct {
	Folder string
	Setup  func()
	Status <-chan string
}

func Run(Options) error { return errors.New("tray: only on Windows; use run") }

func Autostart() bool { return false }

func SetAutostart(bool) error { return errors.New("tray: only on Windows") }
