package main

import (
	"context"
	"errors"
	"flag"
	"log/slog"
	"net/http"
	"os"
	"os/signal"
	"syscall"
	"time"

	"github.com/Rickebo/grab/server/internal/uploads"
)

func main() {
	var config uploads.Config
	addr := flag.String("listen", ":8080", "HTTP listen address")
	flag.StringVar(&config.DataDir, "data", "./data", "persistent storage directory")
	flag.StringVar(&config.PublicURL, "public-url", os.Getenv("GRAB_PUBLIC_URL"), "public base URL")
	flag.Int64Var(&config.MaxUploadBytes, "max-upload-bytes", 1<<30, "maximum bytes per upload")
	flag.DurationVar(&config.DefaultRetention, "retention", 7*24*time.Hour, "default retention")
	flag.DurationVar(&config.MaxRetention, "max-retention", 90*24*time.Hour, "maximum retention")
	flag.DurationVar(&config.OIDC.SessionLifetime, "oidc-session-lifetime", 0, "OIDC upload session lifetime (default 24h)")
	flag.Parse()
	config.Token = os.Getenv("GRAB_TOKEN")
	config.OIDC.Issuer = os.Getenv("GRAB_OIDC_ISSUER")
	config.OIDC.ClientID = os.Getenv("GRAB_OIDC_CLIENT_ID")
	config.OIDC.ClientSecret = os.Getenv("GRAB_OIDC_CLIENT_SECRET")

	if err := run(*addr, config); err != nil {
		slog.Error("grab server", "error", err)
		os.Exit(1)
	}
}

func run(addr string, config uploads.Config) error {
	service, err := uploads.Open(config)
	if err != nil {
		return err
	}
	defer service.Close()

	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()
	cleaned := make(chan struct{})
	go func() {
		defer close(cleaned)
		ticker := time.NewTicker(time.Minute)
		defer ticker.Stop()
		for {
			if err := service.Expire(ctx); err != nil && !errors.Is(err, context.Canceled) {
				slog.Error("expire uploads", "error", err)
			}
			select {
			case <-ctx.Done():
				return
			case <-ticker.C:
			}
		}
	}()

	server := &http.Server{
		Addr:              addr,
		Handler:           service,
		ReadHeaderTimeout: 10 * time.Second,
		IdleTimeout:       time.Minute,
	}
	stopped := make(chan error, 1)
	go func() {
		slog.Info("grab server listening", "address", addr)
		stopped <- server.ListenAndServe()
	}()
	select {
	case err = <-stopped:
		stop()
	case <-ctx.Done():
		shutdown, cancel := context.WithTimeout(context.Background(), 20*time.Second)
		defer cancel()
		err = server.Shutdown(shutdown)
		if err != nil {
			server.Close()
		}
	}
	<-cleaned
	return err
}
