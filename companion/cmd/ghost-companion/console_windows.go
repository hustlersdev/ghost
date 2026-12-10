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

// attachConsole gives the console commands a window. The release build is a GUI program, so it has no console
// of its own. Setup reads answers, so it always opens its own window rather than sharing a shell's input; the
// other commands join the console they were started from, or open one.
func attachConsole(cmd string) {
	const attachParent = ^uintptr(0) // ATTACH_PARENT_PROCESS
	attached := false
	if cmd != "setup" {
		r, _, _ := pAttachConsole.Call(attachParent)
		attached = r != 0
	}
	if !attached {
		if r, _, _ := pAllocConsole.Call(); r == 0 {
			return // already has a console, as a console build does
		}
	}
	if f, err := os.OpenFile("CONIN$", os.O_RDWR, 0); err == nil {
		os.Stdin = f
	}
	if f, err := os.OpenFile("CONOUT$", os.O_RDWR, 0); err == nil {
		os.Stdout, os.Stderr = f, f
	}
}

// launchSelf starts this program again with one argument, in its own window.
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
