//go:build windows

package main

import (
	"strings"
	"testing"
)

func TestRestoreDiagnostic(t *testing.T) {
	const problem = `{"message_type":"error","error":{"message":"error restoring creation time for: example : The system cannot find the path specified."},"during":"restore"}` + "\n"
	const summary = `{"message_type":"summary","seconds_elapsed":464,"total_files":3058,"files_restored":3058,"total_bytes":16397618365,"bytes_restored":16397618365}` + "\n"
	const exit = `{"message_type":"exit_error","code":1,"message":"Fatal: There were 3 errors"}` + "\n"
	const status = `{"message_type":"status","percent_done":0.95}` + "\n"
	input := strings.Repeat(problem, 3) + strings.Repeat(status, 3000) + summary + exit
	tail, count := restoreDiagnostic(strings.NewReader(input))
	if count != 3 || string(tail) != strings.Repeat(problem, 3)+summary+exit {
		t.Fatal("lost timestamp diagnostics under repeated progress updates")
	}
	for name, log := range map[string]string{
		"mixed":         strings.Replace(input, "creation time", "security descriptor", 1),
		"joined":        strings.Replace(input, "specified.", `specified.\nread failed`, 1),
		"partial bytes": strings.Replace(input, "16397618365", "16397618366", 1),
		"partial files": strings.Replace(input, "3058", "3060", 1),
		"skipped":       strings.Replace(input, `"seconds_elapsed"`, `"files_skipped":1,"seconds_elapsed"`, 1),
		"no summary":    strings.Replace(input, summary, "", 1),
		"missing error": strings.TrimPrefix(input, problem),
		"no exit":       strings.TrimSuffix(input, exit),
		"verification":  strings.Replace(input, `"during":"restore"`, `"during":"verify"`, 1),
		"oversize":      strings.Repeat("x", 70000) + "\n" + input,
	} {
		if tail, count := restoreDiagnostic(strings.NewReader(log)); count != 0 || len(tail) > 64<<10 {
			t.Errorf("%s misclassified or unbounded", name)
		}
	}
}
