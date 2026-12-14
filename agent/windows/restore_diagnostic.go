//go:build windows

package main

import (
	"bufio"
	"bytes"
	"encoding/json"
	"fmt"
	"io"
	"strings"
)

// Restic prints its summary before checking restore errors and starting --verify.
// Keep failures local and bounded. Only the count may go to the controller.
func restoreDiagnostic(log io.Reader) ([]byte, int) {
	const limit = 64 << 10
	reader := bufio.NewReaderSize(log, limit)
	var tail []byte
	var timestamps, summaries, exits int
	var fatal string
	other := false
	for {
		line, err := reader.ReadSlice('\n')
		if err != nil && err != io.EOF {
			other = true
			if err != bufio.ErrBufferFull {
				break
			}
		}
		if len(line) == 0 {
			break
		}
		if bytes.HasPrefix(line, []byte(`{"message_type":"status",`)) {
			continue
		}
		tail = append(tail, line...)
		if len(tail) > limit {
			tail = tail[len(tail)-limit:]
		}
		if line[0] != '{' {
			continue
		}
		var event struct {
			Type            string `json:"message_type"`
			During, Message string
			Error           struct{ Message string }
			Code            int
			Files           uint64 `json:"total_files"`
			Restored        uint64 `json:"files_restored"`
			Bytes           uint64 `json:"total_bytes"`
			Copied          uint64 `json:"bytes_restored"`
			Skipped         uint64 `json:"files_skipped"`
			SkippedBytes    uint64 `json:"bytes_skipped"`
		}
		if json.Unmarshal(line, &event) != nil {
			other = true
			continue
		}
		switch event.Type {
		case "error":
			if event.During != "restore" || !strings.HasPrefix(event.Error.Message, "error restoring creation time for: ") || strings.ContainsAny(event.Error.Message, "\r\n") {
				other = true
			}
			timestamps++
		case "summary":
			summaries++
			if event.Files == 0 || event.Files != event.Restored || event.Bytes == 0 || event.Bytes != event.Copied || event.Skipped != 0 || event.SkippedBytes != 0 {
				other = true
			}
		case "exit_error":
			exits++
			fatal = event.Message
			if event.Code != 1 {
				other = true
			}
		default:
			other = true
		}
	}
	if other || summaries != 1 || exits != 1 || timestamps == 0 || fatal != fmt.Sprintf("Fatal: There were %d errors", timestamps) {
		return tail, 0
	}
	return tail, timestamps
}
