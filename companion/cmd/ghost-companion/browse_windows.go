//go:build windows

package main

import (
	"syscall"
	"unsafe"
)

var (
	ole32            = syscall.NewLazyDLL("ole32.dll")
	pCoInitializeEx  = ole32.NewProc("CoInitializeEx")
	pCoTaskMemFree   = ole32.NewProc("CoTaskMemFree")
	pBrowseForFolder = shell32.NewProc("SHBrowseForFolderW")
	pGetPathFromID   = shell32.NewProc("SHGetPathFromIDListW")
)

type browseInfo struct {
	Owner       uintptr
	Root        uintptr
	DisplayName *uint16
	Title       *uint16
	Flags       uint32
	Callback    uintptr
	LParam      uintptr
	Image       int32
}

func browse(title string) string {
	pCoInitializeEx.Call(0, 0x2)
	name := make([]uint16, 260)
	t, _ := syscall.UTF16PtrFromString(title)
	bi := browseInfo{DisplayName: &name[0], Title: t,
		Flags: 0x0001 | 0x0040}
	idl, _, _ := pBrowseForFolder.Call(uintptr(unsafe.Pointer(&bi)))
	if idl == 0 {
		return ""
	}
	defer pCoTaskMemFree.Call(idl)
	path := make([]uint16, 32768)
	if r, _, _ := pGetPathFromID.Call(idl, uintptr(unsafe.Pointer(&path[0]))); r == 0 {
		return ""
	}
	return syscall.UTF16ToString(path)
}
