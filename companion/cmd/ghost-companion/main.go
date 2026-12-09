// GHOST Companion carries the guild's record between the game's saved files and Discord.
//
//	ghost-companion setup   asks for the game's folder and a Discord webhook, and keeps the webhook encrypted
//	ghost-companion run     watches the saved files and keeps the Discord posts up to date (the default)
//	ghost-companion once    does one pass and exits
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
	"strings"
	"time"

	"github.com/hustlersdev/ghost/companion/app"
	"github.com/hustlersdev/ghost/companion/store"
	"github.com/hustlersdev/ghost/companion/webhook"
)

// version is set at build time with -ldflags "-X main.version=...".
var version = "dev"

func main() {
	cmd := "run"
	if len(os.Args) > 1 {
		cmd = os.Args[1]
	}
	dir, err := store.Default(store.NewProtector())
	if err != nil {
		log.Fatal(err)
	}
	cfg, err := dir.LoadConfig()
	if err != nil {
		log.Fatal(err)
	}
	switch cmd {
	case "setup":
		err = setup(dir, cfg)
	case "run", "once":
		err = run(dir, cfg, cmd == "once")
	case "version":
		fmt.Println("GHOST Companion", version)
	default:
		err = fmt.Errorf("unknown command %q; use setup, run, once or version", cmd)
	}
	if err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}

func setup(dir *store.Dir, cfg *store.Config) error {
	in := bufio.NewReader(os.Stdin)
	ask := func(q string) string {
		fmt.Print(q)
		s, _ := in.ReadString('\n')
		return strings.TrimSpace(s)
	}
	wow := ask(fmt.Sprintf("Game folder, the one holding WTF and Interface [%s]: ", cfg.WoW))
	if wow == "" {
		wow = cfg.WoW
	}
	if _, err := os.Stat(filepath.Join(wow, "Interface", "AddOns", "GHOST")); err != nil {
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
	fmt.Println("Saved. This companion's id is", cfg.CID+".")
	fmt.Println("In game, open GHOST's Officers page and press Publish from this PC to let it post.")
	return nil
}

func run(dir *store.Dir, cfg *store.Config, once bool) error {
	if cfg.WoW == "" {
		return errors.New("not set up yet: run ghost-companion setup")
	}
	state, err := dir.LoadState()
	if err != nil {
		return err
	}
	logFile, err := os.OpenFile(filepath.Join(dir.Path, "companion.log"), os.O_CREATE|os.O_APPEND|os.O_WRONLY, 0o600)
	if err != nil {
		return err
	}
	defer logFile.Close()
	logger := log.New(logFile, "", log.LstdFlags)
	a := &app.App{Dir: dir, Config: cfg, State: state, Now: time.Now, Log: logger.Printf}
	raw, err := dir.Webhook(cfg)
	if err != nil {
		return fmt.Errorf("the saved webhook cannot be read on this Windows account; run setup again: %w", err)
	}
	if raw != "" {
		hook, err := webhook.Parse(raw)
		if err != nil {
			return err
		}
		a.Hook, a.HookID = hook, hook.ID
	}
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt)
	defer stop()
	fmt.Println("GHOST Companion", version, "· watching", cfg.WoW, "· Ctrl+C stops")
	last := ""
	for {
		st, err := a.Pass(ctx)
		line := describe(st, err)
		if line != last {
			fmt.Println(time.Now().Format("15:04"), line)
			logger.Println(line)
			last = line
		}
		if once {
			return err
		}
		select {
		case <-ctx.Done():
			return nil
		case <-time.After(5 * time.Second):
		}
	}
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
		line += " · press Publish from this PC on GHOST's Officers page"
	case "no webhook":
		line += " · run setup to add one"
	}
	if st.Carried > 0 {
		line += fmt.Sprintf(" · %d new changes", st.Carried)
	}
	return line
}
