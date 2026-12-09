#if os(macOS) && DEBUG
  import XCTest
  @testable import AuroraAppleInstallerApp

  @MainActor
  final class WindowsMockTests: XCTestCase {
    private static let air = WindowsMockHost(
      board: "j813", model: "Mac17,3", chipName: "Apple M5",
      compatible: ["J813AP", "Mac17,3", "AppleARM"], soc: "t8142",
      macOSVersion: "27.2.1", macOSBuild: "26B131")

    func testOnlyTheM5AirOnSupportedMacOSIsEligible() {
      XCTAssertTrue(WindowsMockEligibility(host: Self.air).isEligible)
      var host = Self.air
      host.macOSVersion = "27.2"
      XCTAssertTrue(WindowsMockEligibility(host: host).isEligible)

      host.macOSVersion = "27.1"
      let oldMacOS = WindowsMockEligibility(host: host)
      XCTAssertFalse(oldMacOS.isEligible)
      XCTAssertTrue(oldMacOS.deviceSupported)
      XCTAssertEqual(oldMacOS.headline, "Windows isn’t supported on this version of macOS")

      host = Self.air
      host.macOSVersion = "27.3"
      XCTAssertFalse(WindowsMockEligibility(host: host).isEligible)

      host = Self.air
      host.board = "j614s"
      host.compatible = ["J614sAP", "Mac15,8", "AppleARM"]
      let otherMac = WindowsMockEligibility(host: host)
      XCTAssertFalse(otherMac.isEligible)
      XCTAssertEqual(otherMac.headline, "Windows isn’t supported on this Mac")

      host = Self.air
      host.soc = "t8132"
      XCTAssertFalse(WindowsMockEligibility(host: host).isEligible)
    }

    func testUnreadableHostIsNotEligible() {
      let empty = WindowsMockEligibility(host: WindowsMockHost(compatible: []))
      XCTAssertFalse(empty.isEligible)
      XCTAssertTrue(empty.checks.allSatisfy { $0.status == .unknown })
    }

    func testDeviceTreeBoardCountsWhenSysctlIsMissing() {
      var host = Self.air
      host.board = nil
      XCTAssertTrue(WindowsMockEligibility(host: host).isEligible)
    }

    func testSwitchesNeedTheSimulation() {
      XCTAssertFalse(
        WindowsMockSwitches.isEnabled(
          isSimulation: false, arguments: ["--windows-mock"], environment: [:]))
      XCTAssertTrue(
        WindowsMockSwitches.isEnabled(
          isSimulation: true, arguments: ["--windows-mock"], environment: [:]))
      XCTAssertTrue(
        WindowsMockSwitches.isEnabled(
          isSimulation: true, arguments: [], environment: ["AURORA_WINDOWS_MOCK": "1"]))
      XCTAssertFalse(
        WindowsMockSwitches.isEnabled(isSimulation: true, arguments: [], environment: [:]))
      XCTAssertTrue(
        WindowsMockSwitches.bypassesEligibility(
          arguments: ["--windows-mock-any-mac"], environment: [:]))
      XCTAssertEqual(
        WindowsMockSwitches.launchStep(arguments: ["--windows-mock-step=space"]), .space)
    }

    func testIneligibleMacStopsUnlessOverridden() {
      var host = Self.air
      host.board = "j514"
      let result = WindowsMockEligibility(host: host)
      let disk = WindowsMockDisk(totalBytes: 494_000_000_000, availableBytes: 160_000_000_000)
      XCTAssertFalse(
        WindowsMockFlow(
          eligibility: result, bypassesEligibility: false, disk: disk, device: .unknown
        ).canContinuePastEligibility)
      XCTAssertTrue(
        WindowsMockFlow(
          eligibility: result, bypassesEligibility: true, disk: disk, device: .unknown
        ).canContinuePastEligibility)
    }

    func testSpaceKeepsMacOSHeadroomAndPartitionSizes() {
      let disk = WindowsMockDisk(totalBytes: 494_000_000_000, availableBytes: 160_000_000_000)
      let flow = WindowsMockFlow(
        eligibility: WindowsMockEligibility(host: Self.air), bypassesEligibility: false,
        disk: disk, device: .unknown)
      XCTAssertEqual(flow.windowsBytes, 127_000_000_000)
      flow.setWindowsShare(1)
      XCTAssertLessThanOrEqual(
        flow.windowsBytes + flow.reservedBytes + WindowsMockFlow.macOSHeadroomBytes,
        disk.availableBytes)
      flow.setWindowsShare(0)
      XCTAssertEqual(flow.windowsBytes, WindowsMockFlow.minimumWindowsBytes)
      XCTAssertEqual(
        flow.partitions.map(\.name), ["WINESP", "MSR", "Windows", "AURSTAGE"])
      XCTAssertEqual(flow.partitions[0].bytes, 300_000_000)
      XCTAssertEqual(flow.partitions[1].bytes, 16_000_000)

      let full = WindowsMockFlow(
        eligibility: WindowsMockEligibility(host: Self.air), bypassesEligibility: false,
        disk: WindowsMockDisk(totalBytes: 245_000_000_000, availableBytes: 60_000_000_000),
        device: .unknown)
      XCTAssertFalse(full.hasRoom)
    }

    func testSimulatedDownloadAndApplyRunToTheFinish() async {
      let flow = WindowsMockFlow(
        eligibility: WindowsMockEligibility(host: Self.air), bypassesEligibility: false,
        disk: WindowsMockDisk(totalBytes: 494_000_000_000, availableBytes: 160_000_000_000),
        device: .unknown, tick: .milliseconds(1))
      flow.go(to: .download)
      for _ in 0..<2000 where flow.step != .space {
        try? await Task.sleep(for: .milliseconds(5))
      }
      XCTAssertEqual(flow.step, .space)
      XCTAssertEqual(flow.downloadedBytes, WindowsMockFlow.imageBytes)
      flow.go(to: .applying)
      for _ in 0..<4000 where flow.step != .finish {
        try? await Task.sleep(for: .milliseconds(5))
      }
      XCTAssertEqual(flow.step, .finish)
      XCTAssertEqual(flow.applyStage, WindowsMockFlow.applyStages.count)
      XCTAssertFalse(flow.vmConsole.isEmpty)
    }
  }
#endif
