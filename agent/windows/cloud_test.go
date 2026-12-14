//go:build windows

package main

import (
	"encoding/csv"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestCloudOptionsKeepKeysOutOfArguments(t *testing.T) {
	d := t.TempDir()
	key := filepath.Join(d, "azure-key.txt")
	secret := strings.Repeat("a", 86) + "=="
	if err := os.WriteFile(key, []byte(secret), 0600); err != nil {
		t.Fatal(err)
	}
	c := Config{Repository: "azure:backups:/device", AzureAccountName: "testaccount", AzureKeyFile: key}
	args, env, err := cloudOptions(c)
	if err != nil || len(args) != 0 || len(env) != 2 {
		t.Fatalf("Azure setup failed: %v", err)
	}
	if !strings.Contains(strings.Join(env, "\n"), secret) {
		t.Fatal("missing child credential")
	}
	c.AzureKeyFile = "relative"
	if _, _, err = cloudOptions(c); err == nil {
		t.Fatal("relative credential file accepted")
	}
	c.AzureKeyFile = key
	c.AzureAccountName = "bad\naccount"
	if _, _, err = cloudOptions(c); err == nil {
		t.Fatal("invalid account accepted")
	}
}

func TestDriveOptionsUseTrustedExecutableAndProtectedConfig(t *testing.T) {
	d := filepath.Join(t.TempDir(), "Space, comma")
	if err := os.Mkdir(d, 0700); err != nil {
		t.Fatal(err)
	}
	exe := filepath.Join(d, "rclone.exe")
	conf := filepath.Join(d, "rclone.conf")
	for _, p := range []string{exe, conf} {
		if err := os.WriteFile(p, []byte("test-only"), 0600); err != nil {
			t.Fatal(err)
		}
	}
	c := Config{Repository: "rclone:drive:backup", RclonePath: exe, RcloneConfigFile: conf}
	args, env, err := cloudOptions(c)
	if err != nil || len(args) != 2 || len(env) != 1 {
		t.Fatalf("Drive setup failed: %v", err)
	}
	option, err := csv.NewReader(strings.NewReader(args[1])).Read()
	if err != nil || len(option) != 1 || option[0] != "rclone.program="+exe {
		t.Fatal("Rclone executable path was split")
	}
	if env[0] != "RCLONE_CONFIG="+conf {
		t.Fatal("config file was not passed to Rclone")
	}
	c.RclonePath = "rclone.exe"
	if _, _, err = cloudOptions(c); err == nil {
		t.Fatal("PATH-relative executable accepted")
	}
	c.RclonePath = exe
	c.RcloneConfigFile = d
	if _, _, err = cloudOptions(c); err == nil {
		t.Fatal("directory accepted as credentials")
	}
}

func TestGoogleCloudOptionsUseProtectedCredentials(t *testing.T) {
	file := filepath.Join(t.TempDir(), "google.json")
	if err := os.WriteFile(file, []byte(`{"type":"authorized_user","client_id":"test","client_secret":"test","refresh_token":"test","token_uri":"https://oauth2.googleapis.com/token"}`), 0600); err != nil {
		t.Fatal(err)
	}
	c := Config{Repository: "gs:backups:/laptop", GCSCredentialsFile: file}
	args, env, err := cloudOptions(c)
	if err != nil || len(args) != 0 || len(env) != 1 || env[0] != "GOOGLE_APPLICATION_CREDENTIALS="+file {
		t.Fatalf("GCS credential file was not supplied: %v", err)
	}
	if err := os.WriteFile(file, []byte(`{"type":"external_account","token_uri":"https://attacker.invalid"}`), 0600); err != nil {
		t.Fatal(err)
	}
	if _, _, err := cloudOptions(c); err == nil {
		t.Fatal("unsupported Google credentials accepted")
	}
}

func TestManagedRecoveryRoundTripDriveToken(t *testing.T) {
	if os.Getenv("FORTRESS_TEST_RESTIC") == "" {
		t.Skip("Windows setup fixture provisions the registry key")
	}
	path := filepath.Join(t.TempDir(), "rclone.conf.dpapi")
	blob, err := cryptCredential([]byte("old-token"), "rclone", true)
	if err != nil {
		t.Fatal(err)
	}
	if err = os.WriteFile(path, blob, 0600); err != nil {
		t.Fatal(err)
	}
	c := Config{RcloneConfigFile: path}
	finish, err := prepareCredentials(&c)
	if err != nil {
		t.Fatal(err)
	}
	if err = os.WriteFile(c.RcloneConfigFile, []byte("refreshed-token"), 0600); err != nil {
		t.Fatal(err)
	}
	if err = finish(); err != nil {
		t.Fatal(err)
	}
	if _, err = os.Stat(c.RcloneConfigFile); !os.IsNotExist(err) {
		t.Fatal("temporary credential survived")
	}
	data, err := readCredential(path, "rclone")
	if err != nil || string(data) != "refreshed-token" {
		t.Fatal("refreshed token lost", err)
	}
	if _, err := readCredential(path, "azure"); err == nil {
		t.Fatal("wrong credential purpose accepted")
	}
}
