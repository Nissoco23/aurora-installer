#if DEBUG
  import AuroraAppleInstallerTrustCore
  import AuroraInstallerUXCore
  import Foundation
  import IOKit

  /// Launch switches for the Windows install flow demo. Debug builds only,
  /// and only inside the simulation (`--simulate` or the preview bundle), so
  /// the demo can never appear in the live installer.
  enum WindowsMockSwitches {
    /// `--windows-mock` or `AURORA_WINDOWS_MOCK=1` offers the Windows demo.
    static func isEnabled(
      isSimulation: Bool, arguments: [String] = CommandLine.arguments,
      environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> Bool {
      isSimulation
        && (arguments.contains("--windows-mock") || environment["AURORA_WINDOWS_MOCK"] == "1")
    }

    /// `--windows-mock-any-mac` or `AURORA_WINDOWS_MOCK_ANY_MAC=1` lets a Mac
    /// that fails the check go on through the demo. The check still runs and
    /// its real result stays on screen.
    static func bypassesEligibility(
      arguments: [String] = CommandLine.arguments,
      environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> Bool {
      arguments.contains("--windows-mock-any-mac")
        || environment["AURORA_WINDOWS_MOCK_ANY_MAC"] == "1"
    }

    /// `--windows-mock-step=NAME` opens the demo on that step, for captures.
    static func launchStep(arguments: [String] = CommandLine.arguments) -> WindowsMockStep? {
      let prefix = "--windows-mock-step="
      return arguments.first { $0.hasPrefix(prefix) }
        .flatMap { WindowsMockStep(rawValue: String($0.dropFirst(prefix.count))) }
    }
  }

  /// What the eligibility check read from this Mac. Every field is read-only:
  /// sysctl, the IORegistry device tree and `sw_vers`.
  struct WindowsMockHost: Equatable, Sendable {
    /// `hw.targettype`, lowercased without "apple," (for example "j813"),
    /// as the installer's own host inspection reads it.
    var board: String?
    /// `hw.model`, for example "Mac17,3".
    var model: String?
    /// `machdep.cpu.brand_string`, for example "Apple M5".
    var chipName: String?
    /// The device tree root's `compatible` list, for example J813AP, Mac17,3.
    var compatible: [String]
    /// The SoC from `IODeviceTree:/arm-io`'s `compatible` ("arm-io,t8142").
    var soc: String?
    /// `sw_vers -productVersion` and `-buildVersion`.
    var macOSVersion: String?
    var macOSBuild: String?

    /// Reads this Mac. Changes nothing.
    static func probe() -> WindowsMockHost {
      let identity = try? AppleSiliconHostInspector().inspectIdentity()
      let board = identity.map { String($0.deviceIdentifier.dropFirst("apple,".count)) }
      let socEntry = registryStrings(path: "IODeviceTree:/arm-io", key: "compatible")
        .first { $0.hasPrefix("arm-io,") }
      return WindowsMockHost(
        board: board, model: identity?.model, chipName: identity?.chip,
        compatible: registryStrings(path: "IODeviceTree:/", key: "compatible"),
        soc: socEntry.map { String($0.dropFirst("arm-io,".count)).lowercased() },
        macOSVersion: swVers("-productVersion"), macOSBuild: swVers("-buildVersion"))
    }

    /// A NUL-separated string list property of a device tree node.
    private static func registryStrings(path: String, key: String) -> [String] {
      let entry = IORegistryEntryFromPath(kIOMainPortDefault, path)
      guard entry != IO_OBJECT_NULL else { return [] }
      defer { IOObjectRelease(entry) }
      guard
        let value = IORegistryEntryCreateCFProperty(
          entry, key as CFString, kCFAllocatorDefault, 0)?
          .takeRetainedValue() as? Data
      else { return [] }
      return value.split(separator: 0).map { String(decoding: $0, as: UTF8.self) }
        .filter { !$0.isEmpty }
    }

    /// `/usr/bin/sw_vers` prints one value and exits; it reads
    /// SystemVersion.plist and changes nothing.
    private static func swVers(_ argument: String) -> String? {
      let process = Process()
      process.executableURL = URL(fileURLWithPath: "/usr/bin/sw_vers")
      process.arguments = [argument]
      let output = Pipe()
      process.standardOutput = output
      process.standardError = FileHandle.nullDevice
      do { try process.run() } catch { return nil }
      let data = output.fileHandleForReading.readDataToEndOfFile()
      process.waitUntilExit()
      guard process.terminationStatus == 0 else { return nil }
      let text = String(decoding: data, as: UTF8.self)
        .trimmingCharacters(in: .whitespacesAndNewlines)
      return text.isEmpty ? nil : text
    }
  }

  /// The Windows demo's eligibility rule: a 13-inch MacBook Air with M5
  /// (board J813, SoC T8142) on macOS 27.2 or 27.2.1. The repository has no
  /// table of Mac model identifiers, so the device matches on the board and
  /// SoC from sysctl and the device tree; `hw.model` is shown, not required.
  struct WindowsMockEligibility: Equatable, Sendable {
    static let board = "j813"
    static let soc = "t8142"
    static let macOSVersions: Set<String> = ["27.2", "27.2.1"]
    static let requirement =
      "Windows (experimental) needs a 13-inch MacBook Air with M5 (J813, T8142) running macOS 27.2 or 27.2.1."

    enum Status: Equatable, Sendable {
      case pass, fail, unknown
    }

    struct Check: Identifiable, Equatable, Sendable {
      let id: String
      let label: String
      let value: String
      let expected: String
      let status: Status
    }

    let host: WindowsMockHost
    let checks: [Check]

    var deviceSupported: Bool { checks.filter { $0.id != "macos" }.allSatisfy { $0.status == .pass } }
    var macOSSupported: Bool { checks.first { $0.id == "macos" }?.status == .pass }
    var isEligible: Bool { checks.allSatisfy { $0.status == .pass } }

    /// The page's headline.
    var headline: String {
      if isEligible { return "This Mac can run the Windows demo" }
      if !deviceSupported { return "Windows isn’t supported on this Mac" }
      return "Windows isn’t supported on this version of macOS"
    }

    /// The Mac's friendly name, when the installer knows the board.
    var macName: String? { host.board.flatMap { MacModelNames.name(for: "apple," + $0) } }

    init(host: WindowsMockHost) {
      self.host = host
      let board = host.board?.lowercased()
      let treeBoard = host.compatible.contains { $0.lowercased() == Self.board + "ap" }
      let boardStatus: Status =
        board == nil && host.compatible.isEmpty
        ? .unknown
        : (board == Self.board || (board == nil && treeBoard)) ? .pass : .fail
      let socStatus: Status = host.soc == nil ? .unknown : host.soc == Self.soc ? .pass : .fail
      let osStatus: Status =
        host.macOSVersion.map { Self.macOSVersions.contains($0) ? .pass : .fail } ?? .unknown
      let unknown = "Couldn’t read"
      let boardValue = [
        host.board?.uppercased(),
        host.compatible.isEmpty ? nil : host.compatible.joined(separator: ", "),
      ].compactMap { $0 }.joined(separator: " · ")
      checks = [
        Check(
          id: "board", label: "Board", value: boardValue.isEmpty ? unknown : boardValue,
          expected: "J813 (J813AP)", status: boardStatus),
        Check(
          id: "soc", label: "Chip",
          value: [host.soc?.uppercased(), host.chipName].compactMap { $0 }
            .joined(separator: " · ").nonEmpty ?? unknown,
          expected: "T8142 (M5)", status: socStatus),
        Check(
          id: "macos", label: "macOS",
          value: host.macOSVersion.map { version in
            host.macOSBuild.map { "\(version) (\($0))" } ?? version
          } ?? unknown,
          expected: "27.2 or 27.2.1", status: osStatus),
      ]
    }

    /// The check for this Mac, read once per launch.
    @MainActor static let thisMac = WindowsMockEligibility(host: .probe())
  }

  extension String {
    fileprivate var nonEmpty: String? { isEmpty ? nil : self }
  }
#endif
