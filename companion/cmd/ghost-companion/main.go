// GHOST Companion carries the guild's record between the game's saved files and Discord.
//
//	ghost-companion          on Windows: an icon in the notification area (the default)
//	ghost-companion setup    asks for the game's folder and a Discord webhook, and keeps the webhook encrypted
//	ghost-companion run      the same work in a console window
//	ghost-companion once     one pass, then exit
//
// It needs no account, password or admin rights, opens no port, and talks only to discord.com.
package main

import (
	"bufio"
	"context"
	"errors"
	"fmt"
	"log"
	"os"
	"os/signal"
	"path/filepath"
	"runtime"
	"strings"
	"time"

	"github.com/hustlersdev/ghost/companion/app"
	"github.com/hustlersdev/ghost/companion/store"
	"github.com/hustlersdev/ghost/companion/tray"
	"github.com/hustlersdev/ghost/companion/webhook"
)

// version is set at build time with -ldflags "-X main.version=...".
var version = "dev"

func main() {
	cmd := "run"
	if runtime.GOOS == "windows" {
		cmd = "tray"
	}
	if len(os.Args) > 1 {
		cmd = os.Args[1]
	}
	if cmd != "tray" {
		attachConsole(cmd)
	}
	dir, err := store.Default(store.NewProtector())
	if err != nil {
		fail(err)
	}
	switch cmd {
	case "setup":
		if err = setup(dir); err != nil {
			fmt.Println("Not saved ·", err)
		}
		fmt.Print("Press Enter to close.")
		_, _ = bufio.NewReader(os.Stdin).ReadString('\n')
		if err != nil {
			os.Exit(1)
		}
	case "run", "once":
		err = console(dir, cmd == "once")
	case "tray":
		err = runTray(dir)
	case "version":
		fmt.Println("GHOST Companion", version)
	default:
		err = fmt.Errorf("unknown command %q; use setup, run, once or version", cmd)
	}
	if err != nil {
		fail(err)
	}
}

func fail(err error) {
	fmt.Fprintln(os.Stderr, err)
	os.Exit(1)
}

func setup(dir *store.Dir) error {
	cfg, err := dir.LoadConfig()
	if err != nil {
		return err
	}
	in := bufio.NewReader(os.Stdin)
	ask := func(q string) string {
		fmt.Print(q)
		s, _ := in.ReadString('\n')
		return strings.Trim(strings.TrimSpace(strings.TrimPrefix(s, "\uFEFF")), `"`)
	}
	fmt.Println("GHOST Companion setup")
	if cfg.WoW == "" {
		cfg.WoW = app.Detect()
	}
	wow := ask(fmt.Sprintf("Game folder, the one holding WTF and Interface [%s]: ", cfg.WoW))
	if wow == "" {
		wow = cfg.WoW
	}
	if !app.Installed(wow) {
		return fmt.Errorf("GHOST is not installed under %s", filepath.Join(wow, "Interface", "AddOns"))
	}
	cfg.WoW = wow
	if err := dir.SaveConfig(cfg); err != nil {
		return err
	}
	raw := ask("Discord webhook address (channel settings, Integrations, Webhooks; Enter keeps the current one): ")
	if raw != "" {
		if _, err := webhook.Parse(raw); err != nil {
			return err
		}
		if err := dir.SetWebhook(cfg, raw); err != nil {
			return err
		}
	}
	fmt.Println("Saved. In game, /reload, open GHOST's Officers page and press Publish from this PC.")
	return nil
}

// worker runs passes and picks up new settings when setup changes them.
type worker struct {
	dir     *store.Dir
	logger  *log.Logger
	a       *app.App
	cfgTime time.Time
}

func newWorker(dir *store.Dir) (*worker, func(), error) {
	f, err := os.OpenFile(filepath.Join(dir.Path, "companion.log"), os.O_CREATE|os.O_APPEND|os.O_WRONLY, 0o600)
	if err != nil {
		return nil, nil, err
	}
	return &worker{dir: dir, logger: log.New(f, "", log.LstdFlags)}, func() { f.Close() }, nil
}

// load reads the settings again when config.json changed since the last pass.
func (w *worker) load() error {
	info, err := os.Stat(filepath.Join(w.dir.Path, "config.json"))
	if err == nil && w.a != nil && info.ModTime().Equal(w.cfgTime) {
		return nil
	}
	if err == nil {
		w.cfgTime = info.ModTime()
	}
	cfg, err := w.dir.LoadConfig()
	if err != nil {
		return err
	}
	state, err := w.dir.LoadState()
	if err != nil {
		return err
	}
	a := &app.App{Dir: w.dir, Config: cfg, State: state, Now: time.Now, Log: w.logger.Printf}
	raw, err := w.dir.Webhook(cfg)
	if err != nil {
		return errors.New("the saved webhook cannot be read on this Windows account; run Set up again")
	}
	if raw != "" {
		hook, err := webhook.Parse(raw)
		if err != nil {
			return err
		}
		a.Hook, a.HookID = hook, hook.ID
	}
	w.a = a
	return nil
}

func (w *worker) pass(ctx context.Context) string {
	if err := w.load(); err != nil {
		return "Problem · " + err.Error()
	}
	if w.a.Config.WoW == "" {
		return "Not set up · choose Set up…"
	}
	st, err := w.a.Pass(ctx)
	return describe(st, err)
}

func console(dir *store.Dir, once bool) error {
	w, done, err := newWorker(dir)
	if err != nil {
		return err
	}
	defer done()
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt)
	defer stop()
	fmt.Println("GHOST Companion", version, "· Ctrl+C stops")
	last := ""
	for {
		line := w.pass(ctx)
		if line != last {
			fmt.Println(time.Now().Format("15:04"), line)
			w.logger.Println(line)
			last = line
		}
		if once {
			return nil
		}
		select {
		case <-ctx.Done():
			return nil
		case <-time.After(5 * time.Second):
		}
	}
}

func runTray(dir *store.Dir) error {
	w, done, err := newWorker(dir)
	if err != nil {
		return err
	}
	defer done()
	cfg, err := dir.LoadConfig()
	if err != nil {
		return err
	}
	// The game folder is found by itself where it can be; setup opens only for what is still missing.
	if cfg.WoW == "" {
		if wow := app.Detect(); wow != "" {
			cfg.WoW = wow
			if err := dir.SaveConfig(cfg); err != nil {
				return err
			}
		}
	}
	if cfg.WoW == "" || cfg.Webhook == "" {
		launchSelf("setup")
	}
	status := make(chan string, 1)
	ctx, stop := context.WithCancel(context.Background())
	defer stop()
	go func() {
		last := ""
		for {
			line := w.pass(ctx)
			if line != last {
				w.logger.Println(line)
				last = line
				select {
				case status <- "GHOST · " + line:
				default:
				}
			}
			select {
			case <-ctx.Done():
				return
			case <-time.After(5 * time.Second):
			}
		}
	}()
	return tray.Run(tray.Options{Folder: dir.Path, Setup: func() { launchSelf("setup") }, Status: status})
}

func describe(st app.Status, err error) string {
	switch {
	case err != nil:
		return "Problem · " + err.Error()
	case st.Problem != "":
		return "Problem · " + st.Problem
	case st.Guild == "":
		return "Waiting for the game to save (log out or /reload)"
	}
	line := st.Guild + " · " + st.Role
	switch st.Role {
	case "no publisher":
		line += " · press Publish from this PC on the Officers page"
	case "no webhook":
		line += " · choose Set up… to add one"
	}
	if st.Carried > 0 {
		line += fmt.Sprintf(" · %d new changes", st.Carried)
	}
	return line
}
