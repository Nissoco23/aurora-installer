# Windows install flow: UI demo (experimental, not a working install)

This branch adds a **dummy** Windows install flow to the installer so its pages can be seen and reviewed. It is a UI prototype only. It never downloads anything, runs diskutil, starts a VM, writes a disk, changes boot policy or the startup disk, touches NVRAM, or asks for a password.

## Guard rails

- All of it is `#if DEBUG`. Release builds contain none of it and still refuse `--simulate` and `--render-windows-mock=`.
- It appears only inside the simulation (`--simulate`, or the `AuroraPreviewOnly` preview bundle), and only with `--windows-mock` (or `AURORA_WINDOWS_MOCK=1`).
- The chooser shows the **Windows · Experimental demo** tile when Developer mode is on (Command-D, or `--preview-developer-mode`) or when this Mac passes the check below.
- Every page carries a "Demo only" banner, the masthead reads "Windows · Experimental demo", and the buttons that would change the Mac say "(Demo)".
- Choosing Windows never creates an `InstallerSession` or a `LiveInstallerEnvironment`: the flow is `WindowsMockFlow`, an in-memory model with timers.

## Run the preview

With Xcode (as for `Run Simulation.command`), from `macOS/`:

```bash
Packaging/build-aurora-preview.sh
open "build-aurora-preview/Aurora Installer.app" --args --simulate --windows-mock --preview-developer-mode
```

Choose **Windows** on the chooser, then Continue. Other switches:

| Switch | Effect |
| --- | --- |
| `--windows-mock-any-mac` or `AURORA_WINDOWS_MOCK_ANY_MAC=1` | A Mac that fails the check can still go through the demo. The real result stays on screen with a "Preview override is on" notice. |
| `--windows-mock-step=eligibility\|terms\|download\|space\|applying\|finish` | Opens the demo on that page (for captures). |
| `--render-windows-mock=DIRECTORY` | Draws every page offscreen to PNG (some in dark too), including unsupported-Mac and old-macOS variants with made-up hosts, then quits. |

The Command Line Tools alone cannot build the app: they ship no SwiftUI or Previews macro plugins (`@Entry`, `#Preview`), and the 27.x SDK also makes `@State` a macro. Use Xcode, or a local build wrapper that works on a copy of the package.

## What is real and what is simulated

| Step | Real | Simulated |
| --- | --- | --- |
| 1. Eligibility | Read-only: `hw.targettype` and `hw.model` through the installer's `AppleSiliconHostInspector`, the device tree root's `compatible` (J813AP) and `IODeviceTree:/arm-io`'s `compatible` (arm-io,t8142) through IOKit, and `sw_vers -productVersion` / `-buildVersion`. Eligible only when the board is J813, the SoC is T8142 and macOS is 27.2 or 27.2.1. The repository has no table of Mac model identifiers, so `hw.model` (Mac17,3 on the test Air) is shown but not required. | Nothing. |
| 2. Terms | The agree checkbox gates Continue. | The text is a placeholder that says the Microsoft Software License Terms apply and support is experimental. |
| 3. Download | Nothing. | A progress bar over a made-up 5.6 GB `install.wim`, then "Verifying". No network request. |
| 4. Space and partitions | Read-only: the startup volume's total and available capacity (`URLResourceValues` of `/`). | The macOS/Windows split (the installer's `DiskBar`, relabelled), a 20 GB macOS headroom and a 64 GB Windows minimum, and the partitions it would create: WINESP (FAT32, 300 MB), MSR (16 MB), Windows (NTFS, the chosen size) and AURSTAGE (FAT32 staging, 12 GB). diskutil is never run. |
| 5. Applying Windows | Nothing. | Eight stages of a "headless apply VM": start the VM, attach the partitions, format, apply the image (with a percentage), add drivers, install aura Stage 2 and Mu plus Windows Boot Manager, write the BCD, check and stop the VM. **Show VM console…** shows invented console lines. |
| 6. Finish | Nothing. | The installer's Recovery hand-off layout, with steps ending at Windows Setup (OOBE). **Shut Down (Demo)** only shows a note. |

## What a real implementation needs

- **Download source.** A signed catalog entry for the Windows image (or a user-supplied ISO/WIM) with a pinned digest, verified like the installer's other payloads. The demo names no Microsoft endpoint.
- **Partitioning.** The layout actually used on the test Air is `~/AuroraSilicon-workspace/boot/fresh-install/air-layout.sh`: it erases one carrier partition and runs `diskutil splitPartition` into WINESP (EFI type, then `newfs_msdos -F 32`), MSR (E3C9E316…), Windows (EBD0A0A2…, unformatted) and AURSTAGE (FAT32, 12 GB), with read-only `check` and `after` verification. A real flow would take the space from the macOS container with the engine's existing resize and journal, then run that split through the privileged helper with the same before/after checks. The Aurora Stage 1 boot object (APFS stub) that every Aurora install needs is not in the demo's partition list and still has to be decided for a Windows-only install.
- **Image-apply VM.** A real headless Virtualization.framework guest (or another applier) that receives only the new partitions, formats NTFS, applies the WIM, injects the J813 drivers and writes the BCD. The helper would own the raw-disk access; the app only shows progress.
- **aura/Mu standalone ESP install.** See `~/AuroraSilicon-workspace/captures/standalone-esp-install.md`: an aura Stage 2 built with `winmu=<ESP PARTUUID>;<path to Mu.fd>` and Mu.fd on the ESP that Stage 1 reads, Windows Boot Manager on WINESP, and Stage 1 enrolment in Recovery as the Linux installs do. The known 0x7B bugcheck under the host-launched path must be fixed first.
- **Terms.** The real Microsoft Software License Terms text, and a record of the agreement.
