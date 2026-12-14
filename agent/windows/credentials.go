//go:build windows

package main

import (
	"bytes"
	"crypto/rand"
	"errors"
	"os"
	"path/filepath"
	"strings"
	"unsafe"

	"golang.org/x/sys/windows"
	"golang.org/x/sys/windows/registry"
)

func encryptedFile(path string) bool { return strings.EqualFold(filepath.Ext(path), ".dpapi") }

// Match the PowerShell installer. Only SYSTEM and elevated administrators
// can read the extra entropy, even if the encrypted files are copied.
func cryptCredential(data []byte, purpose string, protect bool) ([]byte, error) {
	key, err := registry.OpenKey(registry.LOCAL_MACHINE, `SOFTWARE\FortressBackup`, registry.QUERY_VALUE)
	if err != nil {
		return nil, errors.New("Windows credential key unavailable")
	}
	defer key.Close()
	seed, _, err := key.GetBinaryValue("Entropy")
	if err != nil || len(seed) != 32 || len(data) == 0 || len(data) > 1<<20 {
		return nil, errors.New("invalid Windows credential or key")
	}
	entropy := append(seed, purpose...)
	defer clear(entropy)
	defer clear(seed)
	input := windows.DataBlob{Size: uint32(len(data)), Data: &data[0]}
	extra := windows.DataBlob{Size: uint32(len(entropy)), Data: &entropy[0]}
	var out windows.DataBlob
	if protect {
		err = windows.CryptProtectData(&input, nil, &extra, 0, nil, windows.CRYPTPROTECT_UI_FORBIDDEN|windows.CRYPTPROTECT_LOCAL_MACHINE, &out)
	} else {
		err = windows.CryptUnprotectData(&input, nil, &extra, 0, nil, windows.CRYPTPROTECT_UI_FORBIDDEN, &out)
	}
	if err != nil {
		return nil, errors.New("Windows credential protection failed, reconnect this device")
	}
	defer windows.LocalFree(windows.Handle(unsafe.Pointer(out.Data)))
	result := unsafe.Slice(out.Data, out.Size)
	defer clear(result)
	return bytes.Clone(result), nil
}

// Manual setup accepts original inputs. Encrypted files always require valid DPAPI data.
func readCredential(path, purpose string) ([]byte, error) {
	data, err := os.ReadFile(path)
	if err != nil || !encryptedFile(path) {
		return data, err
	}
	return cryptCredential(data, purpose, false)
}

// File-only consumers (OpenSSH, Google and Rclone) get a private, short-lived
// working directory. Create it with a restrictive DACL before writing anything.
func credentialDirectory() (string, error) {
	dir := filepath.Join(os.TempDir(), ".fortress-secrets-"+rand.Text())
	if err := noReparseDirectories(filepath.Dir(dir)); err != nil {
		return "", err
	}
	name, err := windows.UTF16PtrFromString(dir)
	if err != nil {
		return "", err
	}
	sd, err := windows.SecurityDescriptorFromString("D:P(A;OICI;FA;;;SY)(A;OICI;FA;;;BA)")
	if err != nil {
		return "", err
	}
	sa := windows.SecurityAttributes{SecurityDescriptor: sd}
	sa.Length = uint32(unsafe.Sizeof(sa))
	if err := windows.CreateDirectory(name, &sa); err != nil {
		return "", err
	}
	return dir, nil
}

func prepareCredentials(c *Config) (func() error, error) {
	var dir, drivePath string
	var original []byte
	for _, item := range []struct {
		path    *string
		purpose string
	}{
		{&c.PasswordFile, "password"}, {&c.SFTPKeyFile, "ssh"},
		{&c.GCSCredentialsFile, "gcs"}, {&c.RcloneConfigFile, "rclone"},
	} {
		path := *item.path
		if !encryptedFile(path) {
			continue
		}
		if dir == "" {
			var err error
			dir, err = credentialDirectory()
			if err != nil {
				return nil, err
			}
		}
		temp := filepath.Join(dir, item.purpose)
		data, err := readCredential(path, item.purpose)
		if err == nil {
			err = os.WriteFile(temp, data, 0600)
		}
		if err != nil {
			return nil, errors.Join(err, os.RemoveAll(dir))
		}
		*item.path = temp
		if item.purpose == "rclone" {
			drivePath, original = path, data
		} else {
			clear(data)
		}
	}
	return func() error {
		if dir == "" {
			return nil
		}
		var err error
		if drivePath != "" {
			err = saveDriveChanges(c.RcloneConfigFile, drivePath, original)
			clear(original)
		}
		return errors.Join(err, os.RemoveAll(dir))
	}, nil
}

// Rclone can rotate refresh tokens even during a failed transfer.
func saveDriveChanges(temp, path string, original []byte) error {
	data, err := os.ReadFile(temp)
	if err != nil {
		return err
	}
	defer clear(data)
	if bytes.Equal(data, original) {
		return nil
	}
	blob, err := cryptCredential(data, "rclone", true)
	if err != nil {
		return err
	}
	return writePrivateFile(path, blob)
}
