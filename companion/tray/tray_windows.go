//go:build windows

// Package tray shows the companion as an icon in the Windows notification area, with its status as the tooltip
// and a short menu. It calls the Windows API directly, so the companion needs no third-party modules.
package tray

import (
	_ "embed"
	"errors"
	"os"
	"path/filepath"
	"runtime"
	"sync"
	"syscall"
	"unsafe"
)

//go:embed ghost.ico
var icon []byte

// Menu commands.
const (
	cmdSetup = iota + 1
	cmdFolder
	cmdAutostart
	cmdQuit
)

// Options says what the menu does. Status changes arrive on Status; closing it changes nothing.
type Options struct {
	Folder string // opened by "Open GHOST folder"
	Setup  func() // "Set up…"
	Status <-chan string
}

var (
	user32   = syscall.NewLazyDLL("user32.dll")
	shell32  = syscall.NewLazyDLL("shell32.dll")
	kernel32 = syscall.NewLazyDLL("kernel32.dll")

	pRegisterClassEx  = user32.NewProc("RegisterClassExW")
	pCreateWindowEx   = user32.NewProc("CreateWindowExW")
	pDefWindowProc    = user32.NewProc("DefWindowProcW")
	pGetMessage       = user32.NewProc("GetMessageW")
	pTranslateMessage = user32.NewProc("TranslateMessage")
	pDispatchMessage  = user32.NewProc("DispatchMessageW")
	pPostQuitMessage  = user32.NewProc("PostQuitMessage")
	pPostMessage      = user32.NewProc("PostMessageW")
	pDestroyWindow    = user32.NewProc("DestroyWindow")
	pLoadImage        = user32.NewProc("LoadImageW")
	pCreatePopupMenu  = user32.NewProc("CreatePopupMenu")
	pAppendMenu       = user32.NewProc("AppendMenuW")
	pTrackPopupMenu   = user32.NewProc("TrackPopupMenu")
	pDestroyMenu      = user32.NewProc("DestroyMenu")
	pGetCursorPos     = user32.NewProc("GetCursorPos")
	pSetForeground    = user32.NewProc("SetForegroundWindow")
	pGetSystemMetrics = user32.NewProc("GetSystemMetrics")
	pShellNotifyIcon  = shell32.NewProc("Shell_NotifyIconW")
	pShellExecute     = shell32.NewProc("ShellExecuteW")
	pGetModuleHandle  = kernel32.NewProc("GetModuleHandleW")
)

const (
	wmDestroy   = 0x0002
	wmClose     = 0x0010
	wmCommand   = 0x0111
	wmLButtonUp = 0x0202
	wmRButtonUp = 0x0205
	wmApp       = 0x8000
	wmTray      = wmApp + 1
	wmStatus    = wmApp + 2

	nimAdd    = 0
	nimModify = 1
	nimDelete = 2
	nifMsg    = 0x1
	nifIcon   = 0x2
	nifTip    = 0x4

	mfString    = 0x0
	mfGrayed    = 0x1
	mfChecked   = 0x8
	mfSeparator = 0x800

	tpmReturnCmd   = 0x100
	tpmRightButton = 0x2

	imageIcon      = 1
	lrLoadFromFile = 0x10
	smCxSmIcon     = 49
	smCySmIcon     = 50
)

type notifyIconData struct {
	CbSize           uint32
	HWnd             uintptr
	UID              uint32
	UFlags           uint32
	UCallbackMessage uint32
	HIcon            uintptr
	SzTip            [128]uint16
	DwState          uint32
	DwStateMask      uint32
	SzInfo           [256]uint16
	UVersion         uint32
	SzInfoTitle      [64]uint16
	DwInfoFlags      uint32
	GuidItem         [16]byte
	HBalloonIcon     uintptr
}

type wndClassEx struct {
	CbSize        uint32
	Style         uint32
	LpfnWndProc   uintptr
	CbClsExtra    int32
	CbWndExtra    int32
	HInstance     uintptr
	HIcon         uintptr
	HCursor       uintptr
	HbrBackground uintptr
	LpszMenuName  *uint16
	LpszClassName *uint16
	HIconSm       uintptr
}

type point struct{ X, Y int32 }

type msg struct {
	HWnd    uintptr
	Message uint32
	WParam  uintptr
	LParam  uintptr
	Time    uint32
	Pt      point
	Private uint32
}

type tray struct {
	opts   Options
	hwnd   uintptr
	nid    notifyIconData
	mu     sync.Mutex
	status string
}

var current *tray

// Run shows the icon and blocks until Quit is chosen.
func Run(opts Options) error {
	runtime.LockOSThread()
	defer runtime.UnlockOSThread()
	t := &tray{opts: opts, status: "GHOST Companion · starting"}
	current = t
	inst, _, _ := pGetModuleHandle.Call(0)
	class, _ := syscall.UTF16PtrFromString("GHOSTCompanionTray")
	wc := wndClassEx{LpfnWndProc: syscall.NewCallback(wndProc), HInstance: inst, LpszClassName: class}
	wc.CbSize = uint32(unsafe.Sizeof(wc))
	if r, _, _ := pRegisterClassEx.Call(uintptr(unsafe.Pointer(&wc))); r == 0 {
		return errors.New("tray: cannot register the window class")
	}
	title, _ := syscall.UTF16PtrFromString("GHOST Companion")
	hwnd, _, _ := pCreateWindowEx.Call(0, uintptr(unsafe.Pointer(class)), uintptr(unsafe.Pointer(title)), 0,
		0, 0, 0, 0, 0, 0, inst, 0)
	if hwnd == 0 {
		return errors.New("tray: cannot create the window")
	}
	t.hwnd = hwnd
	t.nid = notifyIconData{HWnd: hwnd, UID: 1, UFlags: nifMsg | nifIcon | nifTip, UCallbackMessage: wmTray,
		HIcon: loadIcon(opts.Folder)}
	t.nid.CbSize = uint32(unsafe.Sizeof(t.nid))
	setTip(&t.nid, t.status)
	if r, _, _ := pShellNotifyIcon.Call(nimAdd, uintptr(unsafe.Pointer(&t.nid))); r == 0 {
		return errors.New("tray: Windows refused the notification icon")
	}
	go func() {
		for s := range opts.Status {
			t.mu.Lock()
			t.status = s
			t.mu.Unlock()
			pPostMessage.Call(hwnd, wmStatus, 0, 0)
		}
	}()
	var m msg
	for {
		r, _, _ := pGetMessage.Call(uintptr(unsafe.Pointer(&m)), 0, 0, 0)
		if int32(r) <= 0 {
			return nil
		}
		pTranslateMessage.Call(uintptr(unsafe.Pointer(&m)))
		pDispatchMessage.Call(uintptr(unsafe.Pointer(&m)))
	}
}

// loadIcon writes the embedded icon beside the companion's files, since LoadImage reads icons from a file.
func loadIcon(folder string) uintptr {
	path := filepath.Join(folder, "ghost.ico")
	if err := os.WriteFile(path, icon, 0o600); err != nil {
		return 0
	}
	p, _ := syscall.UTF16PtrFromString(path)
	cx, _, _ := pGetSystemMetrics.Call(smCxSmIcon)
	cy, _, _ := pGetSystemMetrics.Call(smCySmIcon)
	h, _, _ := pLoadImage.Call(0, uintptr(unsafe.Pointer(p)), imageIcon, cx, cy, lrLoadFromFile)
	return h
}

func setTip(nid *notifyIconData, s string) {
	u, _ := syscall.UTF16FromString(s)
	if len(u) > len(nid.SzTip) {
		u = append(u[:len(nid.SzTip)-1], 0)
	}
	nid.SzTip = [128]uint16{}
	copy(nid.SzTip[:], u)
}

func wndProc(hwnd, message, wParam, lParam uintptr) uintptr {
	t := current
	switch message {
	case wmTray:
		if lParam == wmRButtonUp || lParam == wmLButtonUp {
			t.menu()
		}
		return 0
	case wmStatus:
		t.mu.Lock()
		setTip(&t.nid, t.status)
		t.mu.Unlock()
		pShellNotifyIcon.Call(nimModify, uintptr(unsafe.Pointer(&t.nid)))
		return 0
	case wmClose:
		pDestroyWindow.Call(hwnd)
		return 0
	case wmDestroy:
		pShellNotifyIcon.Call(nimDelete, uintptr(unsafe.Pointer(&t.nid)))
		pPostQuitMessage.Call(0)
		return 0
	}
	r, _, _ := pDefWindowProc.Call(hwnd, message, wParam, lParam)
	return r
}

func appendItem(menu uintptr, flags uint32, id int, text string) {
	p, _ := syscall.UTF16PtrFromString(text)
	pAppendMenu.Call(menu, uintptr(flags), uintptr(id), uintptr(unsafe.Pointer(p)))
}

func (t *tray) menu() {
	m, _, _ := pCreatePopupMenu.Call()
	if m == 0 {
		return
	}
	defer pDestroyMenu.Call(m)
	t.mu.Lock()
	status := t.status
	t.mu.Unlock()
	appendItem(m, mfString|mfGrayed, 0, status)
	pAppendMenu.Call(m, mfSeparator, 0, 0)
	appendItem(m, mfString, cmdSetup, "Set up…")
	appendItem(m, mfString, cmdFolder, "Open GHOST folder")
	auto := uint32(mfString)
	if Autostart() {
		auto |= mfChecked
	}
	appendItem(m, auto, cmdAutostart, "Start with Windows")
	pAppendMenu.Call(m, mfSeparator, 0, 0)
	appendItem(m, mfString, cmdQuit, "Quit")
	var pt point
	pGetCursorPos.Call(uintptr(unsafe.Pointer(&pt)))
	// The menu closes when clicked away from only if the window is in front first.
	pSetForeground.Call(t.hwnd)
	cmd, _, _ := pTrackPopupMenu.Call(m, tpmReturnCmd|tpmRightButton, uintptr(pt.X), uintptr(pt.Y), 0, t.hwnd, 0)
	switch cmd {
	case cmdSetup:
		if t.opts.Setup != nil {
			go t.opts.Setup()
		}
	case cmdFolder:
		open(t.opts.Folder)
	case cmdAutostart:
		_ = SetAutostart(!Autostart())
	case cmdQuit:
		pPostMessage.Call(t.hwnd, wmClose, 0, 0)
	}
}

func open(path string) {
	verb, _ := syscall.UTF16PtrFromString("open")
	p, _ := syscall.UTF16PtrFromString(path)
	pShellExecute.Call(0, uintptr(unsafe.Pointer(verb)), uintptr(unsafe.Pointer(p)), 0, 0, 1)
}
