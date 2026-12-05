package main

import (
	"bytes"
	"context"
	"embed"
	"fmt"
	"html/template"
	"log"
	"net/http"
	"os"
	"os/signal"
	"syscall"
	"time"
)

//go:embed main.go index.html
var appFiles embed.FS

var pageTemplate = template.Must(template.ParseFS(appFiles, "index.html"))

type pageData struct {
	PRNumber   string
	Version    string
	MainSource string
	HTMLSource string
}

func envOrDefault(key, fallback string) string {
	if value := os.Getenv(key); value != "" {
		return value
	}
	return fallback
}

func main() {
	mainSource, err := appFiles.ReadFile("main.go")
	if err != nil {
		log.Fatalf("Failed to read embedded Go source: %v", err)
	}
	htmlSource, err := appFiles.ReadFile("index.html")
	if err != nil {
		log.Fatalf("Failed to read embedded HTML source: %v", err)
	}

	mux := http.NewServeMux()

	mux.HandleFunc("/healthz", func(w http.ResponseWriter, r *http.Request) {
		w.WriteHeader(http.StatusOK)
		fmt.Fprint(w, "ok")
	})

	mux.HandleFunc("/ready", func(w http.ResponseWriter, r *http.Request) {
		w.WriteHeader(http.StatusOK)
		fmt.Fprint(w, "ready")
	})

	mux.HandleFunc("/", func(w http.ResponseWriter, r *http.Request) {
		data := pageData{
			PRNumber:   envOrDefault("PR_NUMBER", "N/A"),
			Version:    envOrDefault("APP_VERSION", "dev"),
			MainSource: string(mainSource),
			HTMLSource: string(htmlSource),
		}

		var body bytes.Buffer
		if err := pageTemplate.Execute(&body, data); err != nil {
			log.Printf("Failed to render preview page: %v", err)
			http.Error(w, "Unable to render preview page", http.StatusInternalServerError)
			return
		}

		w.Header().Set("Content-Type", "text/html; charset=utf-8")
		w.WriteHeader(http.StatusOK)
		if _, err := body.WriteTo(w); err != nil {
			log.Printf("Failed to write preview page: %v", err)
		}
	})

	server := &http.Server{
		Addr:         ":8080",
		Handler:      mux,
		ReadTimeout:  5 * time.Second,
		WriteTimeout: 10 * time.Second,
		IdleTimeout:  60 * time.Second,
	}

	go func() {
		log.Printf("Starting server on %s", server.Addr)
		if err := server.ListenAndServe(); err != nil && err != http.ErrServerClosed {
			log.Fatalf("Server failed: %v", err)
		}
	}()

	quit := make(chan os.Signal, 1)
	signal.Notify(quit, syscall.SIGTERM, syscall.SIGINT)
	sig := <-quit
	log.Printf("Received signal %s, shutting down gracefully...", sig)

	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()

	if err := server.Shutdown(ctx); err != nil {
		log.Fatalf("Server forced to shutdown: %v", err)
	}

	log.Println("Server stopped.")
}
