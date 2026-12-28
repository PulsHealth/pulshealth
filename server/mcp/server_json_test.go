package main

import (
	"encoding/json"
	"os"
	"strings"
	"testing"
)

// The MCP Registry refuses an entry whose image does not carry its name, and
// one whose version was forgotten would point at an older image.
func TestRegistryEntryMatchesTheImage(t *testing.T) {
	raw, err := os.ReadFile("server.json")
	if err != nil {
		t.Fatal(err)
	}
	var entry struct {
		Name        string `json:"name"`
		Description string `json:"description"`
		Version     string `json:"version"`
		Packages    []struct {
			Identifier string `json:"identifier"`
		} `json:"packages"`
	}
	if err := json.Unmarshal(raw, &entry); err != nil {
		t.Fatal(err)
	}
	if n := len(entry.Description); n == 0 || n > 100 {
		t.Errorf("description is %d characters; the registry takes 1 to 100", n)
	}
	if len(entry.Packages) != 1 {
		t.Fatalf("%d packages, want the one image", len(entry.Packages))
	}
	if got, want := entry.Packages[0].Identifier, "ghcr.io/pulshealth/mcp:"+entry.Version; got != want {
		t.Errorf("image is %s, want %s", got, want)
	}
	dockerfile, err := os.ReadFile("Dockerfile")
	if err != nil {
		t.Fatal(err)
	}
	if label := `io.modelcontextprotocol.server.name="` + entry.Name + `"`; !strings.Contains(string(dockerfile), label) {
		t.Errorf("Dockerfile has no label %s", label)
	}
}
