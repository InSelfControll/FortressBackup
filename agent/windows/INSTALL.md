# Install Fortress Backup on Windows x64

Download **FortressBackup-Setup-<version>.exe** from
[GitHub Releases](https://github.com/InSelfControll/FortressBackup/releases),
then double-click it and approve the administrator prompt. The single installer
includes Fortress Backup, its agent, and Restic. No ZIP extraction, Go, or
separate Restic download is needed.

For a development build, open the **Windows backup agent** run in GitHub Actions.
Download **fortress-installer-windows-x64** from Artifacts, extract the ZIP, and
run the installer, for example `FortressBackup-Setup-v0.1.2-dev.333.exe`. The separate **fortress-agent-windows-amd64**
artifact contains only the application and agent binaries with their checksums.

The installer adds the app to `C:\Program Files\FortressBackup`, the Start menu,
and Windows **Installed apps**. You can open configuration after Finish or skip
it and configure later. Installing the app does not enroll a client or start an
unconfigured backup task.

To upgrade, close Fortress Backup and run the new installer over the existing
installation. Keep your saved settings and open the app when setup finishes.
Check the sidebar on **Device settings** or **Snapshots** after an update.
**App** shows the installed desktop version. **Agent** shows the separate
background executable used for backups and restores. On a configured device,
let the app reconnect and check that both versions match, including the build
number. If they differ, check the connection status before retrying a restore.

The app and installer now use the Fortress shield/check icon. Current prereleases
are **unsigned** because no verified signing identity is configured. A clean
Defender scan does not guarantee that SmartScreen will recognize a new download.
See [Windows publisher trust](https://github.com/InSelfControll/FortressBackup/blob/main/docs/WINDOWS-TRUST.md) and the release's
`Windows-trust-report.json` for signature and scan results.

## Configure the installed app

Open **Fortress Backup** from the Start menu. Enter the trusted HTTPS controller
address and the enrollment ID/token from **Managed Clients**, then click
**Connect**. Select the repository in the dashboard; a sole saved Restic SFTP, Azure, or Google Drive
repository is assigned automatically during enrollment. Existing enrollments
remain valid.

The repository URL, encryption password, SSH identity, and pinned host key are
retrieved automatically. Use **Add folder** and **Remove** to select folders,
then click **Save and connect**. The app enables Windows OpenSSH if needed,
installs protected credentials, and checks storage and controller access as
SYSTEM before starting the background agent. Errors and progress stay visible.
Use **Undo folder changes** to return to the saved list. **Backup now** becomes
available after you save or undo folder edits. If you edit connection details,
reconnect and save before starting a backup. Closing the app before saving
leaves your current backup configuration unchanged.

Reopen Fortress Backup to edit folders later. It automatically validates the saved connection, updates an older background runtime with the installed release using the existing protected setup/rollback checks, and loads the
selected folders. The saved token stays out of the text box. Saving folder changes preserves
existing exclusions, host name, timeout, and VSS settings.

The repository must already be initialized and reachable from the laptop. Use
a controller HTTPS address with a certificate Windows trusts. An HTTP server IP
cannot be used for credential provisioning. When TLS terminates at a reverse
proxy, set the controller's `TRUST_PROXY` to that proxy's exact addresses.

Verification reads snapshots and sends a heartbeat without claiming a queued
backup. Failed verification rolls back the previous protected files and task.
Diagnostics are in `C:\ProgramData\FortressBackup\setup-check.log` and `agent.log`.
After saving, follow check-ins and operations in **Managed Clients**. A successful
installation/configuration does not mean a backup has completed; test a backup
and a complete restore before relying on it. Windows clients remain pre-production.

## Protect saved credentials

After upgrading, open Fortress Backup and let it reconnect successfully. This
updates the SYSTEM task and replaces old plaintext credentials in ProgramData
with encrypted `*.dpapi` files. If verification fails, the previous installation
is restored. Retry after the current job finishes. Manual deployments must run
the updated task installer and remove any unneeded plaintext setup copies.

The enrollment token is bound to the controller and client ID. Machine DPAPI
also protects the repository password, SSH key, Azure key and cloud credentials.
The additional random key in `HKLM\SOFTWARE\FortressBackup` and the installed
files are restricted to SYSTEM and local administrators. Keep the registry key
when retaining configuration. A copied folder alone cannot unlock these files.

External tools receive temporary files in a restricted Windows temp directory.
The agent excludes them from backups and removes them on return. An abrupt
shutdown can leave restricted temporary files. A local administrator or SYSTEM
can still access credentials. If older copies were exposed, revoke the old
enrollment, enroll again and rotate affected storage credentials.

## Backup progress

The dashboard and Windows app display measured Restic progress for the current operation. Network delays are marked; 100% is not displayed as a successful backup until the agent reports success. Older runtimes display an activity bar without a percentage. Finish an active backup before upgrading the runtime; measured progress is available on the next run.

## Snapshots and backup

Click **Backup now** to save a new snapshot. **Snapshots** loads saved backups
on the first visit and keeps the current folder and checkmarks when you switch
screens. **Refresh snapshots** clears the selection and reloads the list.

## Browse and restore saved backups

A backup creates a Restic **snapshot**, a saved version of the selected files.
Listing snapshots does not create another backup. Windows VSS snapshots are
separate temporary source copies used to read files consistently during backup.

Open **Snapshots** to load saved versions using the saved controller credentials.
Leave **Include other devices** checked to recover from a previous device in this same repository, even if its enrollment was removed. Click **Refresh snapshots** after changing this option. The replacement device must have this repository assigned and configured. Choose a saved backup, select a folder and click **Open folder** to browse, and check individual files
or folders. Press **Enter** to open the highlighted folder and **Backspace** to
go up one level. Use **Restore selected** for the checked items. **Restore entire
backup** asks for confirmation and includes unchecked items. A checked folder
includes its contents; up to 100 selections are allowed per restore. Selections
remain checked when you navigate between folders. **Clear selection** resets them.

Snapshots show the full backup size when Restic saved it. Selecting individual
files shows their combined size across folders. For folder selections or older
snapshots without size information, the app waits for Restic to measure the
restore. These are logical file sizes. Actual disk space used can differ.
The progress bar shows bytes restored out of the measured total. Wait for
**Restore finished** before using the files, even if all bytes have been copied.

Restored files go into a new folder under
`C:\ProgramData\FortressBackup\restores\<job-id>`; original files are preserved.
Use **Open restored folder** after completion, then copy recovered files to their
final location. This protected folder requires administrator access. A failed
restore can leave partial files there. The agent saves the last 64 KiB of the
failed restore log (excluding repetitive progress updates) in `C:\ProgramData\FortressBackup\last-restore-error.log`.
Compare its job ID with the restore folder name. This diagnostic survives
idle check-ins and is replaced on the next failed restore.

**Files copied, verification skipped** means Restic reported all files and bytes
copied but could not set creation times. Restic exits before verifying file
contents in this case. The job stays failed. Check the affected entries in the
local log and verify important files before relying on the copy.

The dashboard offers the same controls under **Managed Clients → Browse backups
and restore**. The laptop must be online and configured. Requests remain queued
until the agent checks in; progress and the actual operation appear on the dashboard.
After upgrading, open the app. Reconnecting automatically verifies and updates an older background runtime. If a backup is active, wait for it to finish and refresh the connection. Clicking the app again
restores and focuses its existing native application window. No PowerShell console is launched to display it.

## Cancel and manage enrollments

Use **Cancel operation** in recovery, **Cancel job** in Managed Clients, or the
cancel control on an active SSH job. Queued jobs cancel immediately. Running jobs
show cancellation requested until the agent stops them; an offline device must
check in before it can acknowledge the request. Upgrade old agents for running
job cancellation. Partial restore files can remain in the new recovery folder.

Disabled enrollments have **Enable** and **Remove enrollment** actions in Managed
Clients. Removal revokes the controller token and deletes controller history; it
never deletes Restic snapshots. Disable and stop active jobs before removal.

## Upgrade and uninstall

Run the newer installer to upgrade the app. Saved configuration and the existing
background task are retained; reopen the app and save to update its protected
runtime files. Wait for active backups to finish before applying configuration.

Uninstall through Windows **Installed apps**. This removes the app, shortcuts,
and its background task/runtime. Saved settings and credentials in
`C:\ProgramData\FortressBackup` are retained for reinstall. Backup repositories
are never deleted.

The ZIP and individual files remain available for advanced/manual deployment.
`fortress-agent.exe` is the background runner. For ordinary installation, use the
single **FortressBackup-Setup-<version>.exe** installer.

## Advanced manual configuration

Use this only for an independently managed configuration. The guided setup above
automatically provisions saved credentials; no repository password entry is needed.

1. Verify the ZIP's SHA-256 against the release's `SHA256SUMS`, then extract it to
   `C:\FortressSetup`. The commands below assume that directory.
2. In Fortress, enroll the laptop and save its one-time ID and token. Write the
   token to `C:\FortressSetup\agent-token.txt` without displaying it in logs.
3. Copy `agent.example.json` to `agent.json`. Replace every `YOUR_` or `PASTE_`
   placeholder and the repository username. Set `sources` to the folders you want
   backed up, and edit `excludes` if needed. The controller URL must use trusted
   HTTPS; an HTTP IP address cannot be used by the Windows agent.
4. Save the repository's existing encryption password in
   `C:\FortressSetup\repository-password.txt`. Initialize a new encrypted Restic
   repository separately if it does not exist. Never initialize over another
   backup engine's repository or guess the password of an existing repository.
5. Enable the Windows OpenSSH client. Configure the dedicated storage SSH identity
   and verified host key for **SYSTEM**, which runs the task. Its profile is normally
   `C:\Windows\System32\config\systemprofile\.ssh`. Protect the private key and
   SSH configuration so only SYSTEM and Administrators can modify them. Finish SSH
   private-key files with a newline. Do not disable host-key verification.
6. Open PowerShell as Administrator and run:

```powershell
Set-Location C:\FortressSetup
$agentHash = ((Select-String -Path .\SHA256SUMS -Pattern '  fortress-agent.exe$').Line -split '\s+')[0]
$resticHash = ((Select-String -Path .\SHA256SUMS -Pattern '  restic.exe$').Line -split '\s+')[0]
.\install-task.ps1 -AgentPath .\fortress-agent.exe -ConfigPath .\agent.json `
  -AgentSha256 $agentHash -ResticSha256 $resticHash -Managed -VerifySetup
Start-ScheduledTask -TaskName FortressBackup-Windows
```

The installer copies protected files to `C:\ProgramData\FortressBackup` and
registers a SYSTEM task that polls every minute. A pending operation can start on
the first check-in. The dashboard and **Managed Clients** show check-ins and queued,
running, completed, or failed operations. They do not show file-level progress.

If the client remains **Awaiting setup**, check the scheduled task's result and
run the installed agent from an elevated terminal to inspect configuration errors:

```powershell
& 'C:\ProgramData\FortressBackup\fortress-agent.exe' `
  -config 'C:\ProgramData\FortressBackup\agent.json' -operation managed
```

The manual check can execute a queued backup. Do not run it alongside the scheduled
task. Preserve the token and encryption password, and test a complete restore.
See `MANAGED.md` for recovery safeguards and current limitations.
