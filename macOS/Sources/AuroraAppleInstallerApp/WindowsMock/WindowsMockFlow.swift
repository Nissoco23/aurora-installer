#if DEBUG
  import AuroraAppleInstallerTrustCore
  import AuroraInstallerUXCore
  import Foundation
  import Observation

  /// The Windows demo's pages, in order.
  enum WindowsMockStep: String, CaseIterable, Sendable {
    case eligibility, terms, download, space, applying, finish
  }

  /// This Mac's startup disk, read for display only.
  struct WindowsMockDisk: Equatable, Sendable {
    /// The startup volume's container size.
    var totalBytes: UInt64
    /// What macOS can still free for an important use.
    var availableBytes: UInt64

    /// `URLResourceValues` of `/`: a read-only query, no diskutil.
    static func probe() -> WindowsMockDisk {
      let values = try? URL(fileURLWithPath: "/").resourceValues(forKeys: [
        .volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey,
      ])
      return WindowsMockDisk(
        totalBytes: UInt64(max(0, values?.volumeTotalCapacity ?? 0)),
        availableBytes: UInt64(max(0, values?.volumeAvailableCapacityForImportantUsage ?? 0)))
    }
  }

  /// One partition the real flow would create in the space taken from macOS,
  /// as `air-layout.sh split` made them on the test Air.
  struct WindowsMockPartition: Identifiable, Equatable, Sendable {
    let name: String
    let role: String
    let format: String
    let bytes: UInt64
    var id: String { name }
  }

  /// The Windows demo: every step is simulated in memory. It never downloads,
  /// runs diskutil, starts a VM, writes a disk, changes startup settings or
  /// asks for a password.
  @MainActor @Observable
  final class WindowsMockFlow {
    static let espBytes: UInt64 = 300_000_000
    static let msrBytes: UInt64 = 16_000_000
    static let stagingBytes: UInt64 = 12_000_000_000
    static let minimumWindowsBytes: UInt64 = 64_000_000_000
    static let preferredWindowsBytes: UInt64 = 128_000_000_000
    /// Room macOS keeps free after the resize.
    static let macOSHeadroomBytes: UInt64 = 20_000_000_000
    static let imageName = "Windows 11 Arm64 (install.wim)"
    static let imageBytes: UInt64 = 5_600_000_000

    static let applyStages: [(title: String, detail: String)] = [
      ("Starting the apply VM", "A headless VM inside Aurora Installer: 2 CPUs, 2 GB memory, no display."),
      ("Attaching the Windows partitions", "WINESP, MSR, Windows and AURSTAGE are passed to the VM."),
      ("Formatting Windows", "NTFS on the Windows partition, FAT32 on WINESP."),
      ("Applying the Windows image", imageName + ", image 1, to the Windows partition."),
      ("Adding drivers", "Aurora drivers for J813: storage, display, keyboard and trackpad, Wi‑Fi, audio."),
      ("Installing aura and Mu", "aura Stage 2 and the Mu UEFI firmware, then Windows Boot Manager on WINESP."),
      ("Writing the boot configuration", "BCD on WINESP: Windows Setup starts on first boot."),
      ("Checking and stopping the VM", "The VM verifies the files and shuts down."),
    ]
    /// The stage whose progress is shown as a percentage.
    static let imageStage = 3

    var step: WindowsMockStep
    let eligibility: WindowsMockEligibility
    let bypassesEligibility: Bool
    let disk: WindowsMockDisk
    let device: MacHeaderDisplay
    var agreed = false
    var downloadedBytes: UInt64 = 0
    var verifying = false
    var windowsBytes: UInt64
    var spaceAcknowledged = false
    var applyStage = 0
    var applyFraction = 0.0
    var applyStartedAt = Date()
    var vmConsole = [String]()
    var shutdownNote: String?
    private var timer: Task<Void, Never>?
    /// Seconds per simulated tick; renders freeze a state instead.
    private let tick: Duration

    init(
      eligibility: WindowsMockEligibility, bypassesEligibility: Bool, disk: WindowsMockDisk,
      device: MacHeaderDisplay, step: WindowsMockStep = .eligibility,
      tick: Duration = .milliseconds(100)
    ) {
      self.eligibility = eligibility
      self.bypassesEligibility = bypassesEligibility
      self.disk = disk
      self.device = device
      self.step = step
      self.tick = tick
      windowsBytes = 0
      windowsBytes = Self.wholeGB(min(maximumWindowsBytes, Self.preferredWindowsBytes))
      if windowsBytes < Self.minimumWindowsBytes { windowsBytes = Self.minimumWindowsBytes }
    }

    // MARK: Eligibility

    var canContinuePastEligibility: Bool { eligibility.isEligible || bypassesEligibility }

    // MARK: Space

    var reservedBytes: UInt64 { Self.espBytes + Self.msrBytes + Self.stagingBytes }
    var shareBytes: UInt64 { windowsBytes + reservedBytes }
    var macOSBytes: UInt64 { disk.totalBytes > shareBytes ? disk.totalBytes - shareBytes : 0 }
    var maximumWindowsBytes: UInt64 {
      let spare = Int64(disk.availableBytes) - Int64(Self.macOSHeadroomBytes) - Int64(reservedBytes)
      return spare > 0 ? UInt64(spare) : 0
    }
    var hasRoom: Bool { maximumWindowsBytes >= Self.minimumWindowsBytes }

    var partitions: [WindowsMockPartition] {
      [
        WindowsMockPartition(
          name: "WINESP", role: "EFI system partition", format: "FAT32", bytes: Self.espBytes),
        WindowsMockPartition(
          name: "MSR", role: "Microsoft reserved", format: "None", bytes: Self.msrBytes),
        WindowsMockPartition(
          name: "Windows", role: "Microsoft basic data", format: "NTFS", bytes: windowsBytes),
        WindowsMockPartition(
          name: "AURSTAGE", role: "Staging for setup files", format: "FAT32",
          bytes: Self.stagingBytes),
      ]
    }

    /// The Windows share of the disk bar (0...1) chosen by a drag.
    func setWindowsShare(_ fraction: Double) {
      guard hasRoom else { return }
      let requested = Double(disk.totalBytes) * min(1, max(0, fraction)) - Double(reservedBytes)
      let clamped = min(
        Double(maximumWindowsBytes), max(Double(Self.minimumWindowsBytes), requested))
      windowsBytes = Self.wholeGB(UInt64(clamped))
      spaceAcknowledged = false
    }

    static func wholeGB(_ bytes: UInt64) -> UInt64 { bytes / 1_000_000_000 * 1_000_000_000 }

    // MARK: Navigation

    func go(to next: WindowsMockStep) {
      timer?.cancel()
      timer = nil
      step = next
      InstallerLog.progress("Windows demo: \(next.rawValue) (simulated; nothing on this Mac changes)")
      switch next {
      case .download: startDownload()
      case .applying: startApplying()
      default: break
      }
    }

    func stop() {
      timer?.cancel()
      timer = nil
    }

    // MARK: Simulated download

    private func startDownload() {
      downloadedBytes = 0
      verifying = false
      timer = Task { [weak self, tick] in
        while let self, !Task.isCancelled, self.downloadedBytes < Self.imageBytes {
          try? await Task.sleep(for: tick)
          self.downloadedBytes = min(Self.imageBytes, self.downloadedBytes + 70_000_000)
        }
        guard let self, !Task.isCancelled else { return }
        self.verifying = true
        try? await Task.sleep(for: tick * 12)
        guard !Task.isCancelled else { return }
        self.go(to: .space)
      }
    }

    // MARK: Simulated apply VM

    private func startApplying() {
      applyStage = 0
      applyFraction = 0
      applyStartedAt = Date()
      vmConsole = []
      timer = Task { [weak self, tick] in
        for stage in Self.applyStages.indices {
          guard let self, !Task.isCancelled else { return }
          self.applyStage = stage
          self.applyFraction = 0
          self.vmConsole.append(contentsOf: Self.consoleLines(stage))
          let ticks = stage == Self.imageStage ? 60 : 12
          for index in 1...ticks {
            try? await Task.sleep(for: tick)
            guard !Task.isCancelled else { return }
            self.applyFraction = Double(index) / Double(ticks)
          }
        }
        guard let self, !Task.isCancelled else { return }
        self.applyStage = Self.applyStages.count
        self.go(to: .finish)
      }
    }

    /// What the simulated VM prints for a stage. Invented, like the
    /// simulation's helper log: nothing runs.
    static func consoleLines(_ stage: Int) -> [String] {
      switch stage {
      case 0:
        [
          "[vm] Virtualization.framework guest (simulated): 2 vCPU, 2048 MiB, no display",
          "[vm] boot: apply environment ready",
        ]
      case 1: ["[vm] attach: WINESP, MSR, Windows, AURSTAGE (simulated block devices)"]
      case 2: ["[vm] format: Windows as NTFS, WINESP as FAT32 (simulated)"]
      case 3:
        [
          "[vm] apply: install.wim image 1 -> Windows (simulated)",
          "[vm] apply: 100% (no bytes written)",
        ]
      case 4: ["[vm] drivers: aurora-j813 pack (simulated)"]
      case 5:
        [
          "[vm] firmware: aura Stage 2 + Mu.fd (simulated)",
          "[vm] bootmgr: \\EFI\\Microsoft\\Boot\\bootmgfw.efi on WINESP (simulated)",
        ]
      case 6: ["[vm] bcd: {bootmgr} {default} -> Windows (simulated)"]
      default: ["[vm] verify: ok (simulated)", "[vm] poweroff"]
      }
    }

    // MARK: Finish

    func shutDown() {
      shutdownNote =
        "Demo: your Mac stays on. The real installer would shut down here."
    }
  }

  /// The chooser's words for the Windows demo tile.
  enum WindowsMockText {
    static let tileSubtitle = "Experimental demo"
    static let tileAccessibilityLabel = "Windows, experimental demo"
    static let chooserNotice =
      "Windows is an experimental demo of a planned install flow. It downloads nothing and changes nothing on this Mac. Windows is a trademark of the Microsoft group of companies."
  }
#endif
