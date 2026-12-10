//go:build windows

package tray

import (
	"os"
	"syscall"
	"unsafe"
)

// The companion starts with Windows through the current user's Run key, which needs no admin rights and is
// removed by turning the menu item off.
const (
	runKey    = `Software\Microsoft\Windows\CurrentVersion\Run`
	valueName = "GHOST Companion"
	hkcu      = 0x80000001
	keyQuery  = 0x0001
	keySet    = 0x0002
	regSZ     = 1
)

var (
	advapi32    = syscall.NewLazyDLL("advapi32.dll")
	pRegOpenKey = advapi32.NewProc("RegOpenKeyExW")
	pRegClose   = advapi32.NewProc("RegCloseKey")
	pRegQuery   = advapi32.NewProc("RegQueryValueExW")
	pRegSet     = advapi32.NewProc("RegSetValueExW")
	pRegDelete  = advapi32.NewProc("RegDeleteValueW")
)

func openRun(access uintptr) (uintptr, bool) {
	var key uintptr
	path, _ := syscall.UTF16PtrFromString(runKey)
	r, _, _ := pRegOpenKey.Call(hkcu, uintptr(unsafe.Pointer(path)), 0, access, uintptr(unsafe.Pointer(&key)))
	return key, r == 0
}

// Autostart reports whether the companion starts with Windows.
func Autostart() bool {
	key, ok := openRun(keyQuery)
	if !ok {
		return false
	}
	defer pRegClose.Call(key)
	name, _ := syscall.UTF16PtrFromString(valueName)
	r, _, _ := pRegQuery.Call(key, uintptr(unsafe.Pointer(name)), 0, 0, 0, 0)
	return r == 0
}

// SetAutostart adds or removes the companion from the user's Run key.
func SetAutostart(on bool) error {
	key, ok := openRun(keySet)
	if !ok {
		return syscall.EACCES
	}
	defer pRegClose.Call(key)
	name, _ := syscall.UTF16PtrFromString(valueName)
	if !on {
		pRegDelete.Call(key, uintptr(unsafe.Pointer(name)))
		return nil
	}
	exe, err := os.Executable()
	if err != nil {
		return err
	}
	data, _ := syscall.UTF16FromString(`"` + exe + `"`)
	r, _, _ := pRegSet.Call(key, uintptr(unsafe.Pointer(name)), 0, regSZ, uintptr(unsafe.Pointer(&data[0])),
		uintptr(len(data)*2))
	if r != 0 {
		return syscall.Errno(r)
	}
	return nil
}
