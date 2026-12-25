package main

import (
	"context"
	"os"
	"testing"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"
)

func TestPoolConfigTurnsJITOff(t *testing.T) {
	t.Parallel()

	config, err := poolConfig("postgres://api_reader:x@localhost:5432/postgres?sslmode=disable")
	if err != nil {
		t.Fatal(err)
	}
	if got := config.ConnConfig.RuntimeParams["jit"]; got != "off" {
		t.Errorf("jit = %q, want off", got)
	}
	if _, err := poolConfig("postgres://%"); err == nil {
		t.Error("a malformed URL was accepted")
	}
}

func TestIntegrationPoolRunsWithoutJIT(t *testing.T) {
	url := os.Getenv("DATABASE_URL")
	if url == "" {
		skipIntegration(t, "DATABASE_URL is unset")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()
	config, err := poolConfig(url)
	if err != nil {
		t.Fatal(err)
	}
	pool, err := pgxpool.NewWithConfig(ctx, config)
	if err != nil {
		t.Fatal(err)
	}
	defer pool.Close()
	var jit string
	if err := pool.QueryRow(ctx, "SHOW jit").Scan(&jit); err != nil {
		t.Fatal(err)
	}
	if jit != "off" {
		t.Errorf("SHOW jit = %q, want off", jit)
	}
}
