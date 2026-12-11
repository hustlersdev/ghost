//go:build !windows

package store

import "errors"

type none struct{}

func (none) Protect([]byte) ([]byte, error) {
	return nil, errors.New("store: secrets are kept only on Windows")
}
func (none) Unprotect([]byte) ([]byte, error) {
	return nil, errors.New("store: secrets are kept only on Windows")
}

// NewProtector returns the protector for this system. Off Windows the companion keeps no secrets.
func NewProtector() Protector { return none{} }
