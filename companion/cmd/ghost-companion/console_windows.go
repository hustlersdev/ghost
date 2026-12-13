//go:build windows

package main

import (
	"os"
	"syscall"
	"unsafe"
)

var (
	kernel32       = syscall.NewLazyDLL("kernel32.dll")
	shell32        = syscall.NewLazyDLL("shell32.dll")
	pAttachConsole = kernel32.NewProc("AttachConsole")
	pAllocConsole  = kernel32.NewProc("AllocConsole")
	pShellExecute  = shell32.NewProc("ShellExecuteW")
)

func attachConsole(cmd string) {
	const attachParent = ^uintptr(0)
	attached := false
	if cmd != "setup" {
		r, _, _ := pAttachConsole.Call(attachParent)
		attached = r != 0
	}
	if !attached {
		if r, _, _ := pAllocConsole.Call(); r == 0 {
			return
		}
	}
	if f, err := os.OpenFile("CONIN$", os.O_RDWR, 0); err == nil {
		os.Stdin = f
	}
	if f, err := os.OpenFile("CONOUT$", os.O_RDWR, 0); err == nil {
		os.Stdout, os.Stderr = f, f
	}
}

func launchSelf(arg string) {
	exe, err := os.Executable()
	if err != nil {
		return
	}
	verb, _ := syscall.UTF16PtrFromString("open")
	file, _ := syscall.UTF16PtrFromString(exe)
	params, _ := syscall.UTF16PtrFromString(arg)
	pShellExecute.Call(0, uintptr(unsafe.Pointer(verb)), uintptr(unsafe.Pointer(file)),
		uintptr(unsafe.Pointer(params)), 0, 1)
}
