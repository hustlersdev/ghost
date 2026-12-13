//go:build windows

package store

import (
	"errors"
	"syscall"
	"unsafe"
)

type DPAPI struct{}

var (
	crypt32          = syscall.NewLazyDLL("crypt32.dll")
	kernel32         = syscall.NewLazyDLL("kernel32.dll")
	procProtect      = crypt32.NewProc("CryptProtectData")
	procUnprotect    = crypt32.NewProc("CryptUnprotectData")
	procLocalFree    = kernel32.NewProc("LocalFree")
	entropy          = []byte("GHOST companion")
	errDPAPI         = errors.New("store: Windows could not protect the secret")
	cryptUIForbidden = 0x1
)

type blob struct {
	n    uint32
	data *byte
}

func newBlob(b []byte) *blob {
	if len(b) == 0 {
		return &blob{}
	}
	return &blob{n: uint32(len(b)), data: &b[0]}
}

func (b *blob) bytes() []byte {
	out := make([]byte, b.n)
	copy(out, unsafe.Slice(b.data, b.n))
	return out
}

func call(proc *syscall.LazyProc, in []byte) ([]byte, error) {
	var out blob
	r, _, _ := proc.Call(uintptr(unsafe.Pointer(newBlob(in))), 0, uintptr(unsafe.Pointer(newBlob(entropy))), 0, 0,
		uintptr(cryptUIForbidden), uintptr(unsafe.Pointer(&out)))
	if r == 0 {
		return nil, errDPAPI
	}
	defer procLocalFree.Call(uintptr(unsafe.Pointer(out.data)))
	return out.bytes(), nil
}

func (DPAPI) Protect(b []byte) ([]byte, error) { return call(procProtect, b) }

func (DPAPI) Unprotect(b []byte) ([]byte, error) { return call(procUnprotect, b) }

func NewProtector() Protector { return DPAPI{} }
