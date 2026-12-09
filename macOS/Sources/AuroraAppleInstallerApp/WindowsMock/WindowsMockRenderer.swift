#if DEBUG
  import AppKit
  import AuroraAppleInstallerTrustCore
  import AuroraInstallerUXCore
  import SwiftUI

  /// Debug-only: draws every page of the Windows demo offscreen to PNG
  /// (`--render-windows-mock=DIRECTORY`), with `FlowRenderer`'s window size
  /// and styling. The eligibility page uses this Mac's real check; the
  /// unsupported variants use made-up hosts. Nothing on the Mac changes.
  @MainActor
  enum WindowsMockRenderer {
    static func run(directory: URL) async {
      try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
      var number = 0
      func save(_ image: NSBitmapImageRep?, _ name: String) {
        number += 1
        guard let image, let data = image.representation(using: .png, properties: [:]) else {
          fputs("render-windows-mock: \(name) failed\n", stderr)
          return
        }
        let file = directory.appendingPathComponent(String(format: "%02d-%@.png", number, name))
        try? data.write(to: file)
        print(file.path)
      }

      let device = MacHeaderDisplay.inspect(isSimulation: false)
      let disk = WindowsMockDisk.probe()
      func flow(
        _ step: WindowsMockStep, eligibility: WindowsMockEligibility = .thisMac,
        bypass: Bool = false
      ) -> WindowsMockFlow {
        // A frozen page: the step is set without starting its simulation.
        WindowsMockFlow(
          eligibility: eligibility, bypassesEligibility: bypass, disk: disk, device: device,
          step: step)
      }
      func page(_ flow: WindowsMockFlow, dark: Bool = false) async -> NSBitmapImageRep? {
        await FlowRenderer.render(
          WindowsMockFlowView(flow: flow).environment(\.developerModeTurnOff, {}), dark: dark)
      }

      for dark in [false, true] {
        save(
          await FlowRenderer.render(
            AuroraWelcomeView(
              selection: .constant(AuroraInstallationSelection()), device: device,
              distributions: DeveloperMode.distributions(isOn: true), showsWindowsMock: true,
              windowsMockSelected: .constant(true), onContinue: {}
            )
            .environment(\.developerModeTurnOff, {}), dark: dark),
          dark ? "chooser-windows-dark" : "chooser-windows")
      }

      save(await page(flow(.eligibility)), "eligibility-this-mac")
      let otherMac = WindowsMockEligibility(
        host: WindowsMockHost(
          board: "j514", model: "Mac15,6", chipName: "Apple M3 Pro",
          compatible: ["J514sAP", "Mac15,6", "AppleARM"], soc: "t6030",
          macOSVersion: "27.2.1", macOSBuild: "26B131"))
      let oldMacOS = WindowsMockEligibility(
        host: WindowsMockHost(
          board: "j813", model: "Mac17,3", chipName: "Apple M5",
          compatible: ["J813AP", "Mac17,3", "AppleARM"], soc: "t8142",
          macOSVersion: "27.1", macOSBuild: "26A340"))
      save(await page(flow(.eligibility, eligibility: otherMac)), "eligibility-unsupported-mac")
      save(await page(flow(.eligibility, eligibility: oldMacOS)), "eligibility-unsupported-macos")
      save(
        await page(flow(.eligibility, eligibility: otherMac, bypass: true)),
        "eligibility-preview-override")

      let terms = flow(.terms)
      save(await page(terms), "terms")
      terms.agreed = true
      save(await page(terms), "terms-agreed")

      let download = flow(.download)
      download.downloadedBytes = 2_380_000_000
      save(await page(download), "download")

      let space = flow(.space)
      save(await page(space), "space")
      space.spaceAcknowledged = true
      save(await page(space, dark: true), "space-dark")

      let applying = flow(.applying)
      applying.applyStage = WindowsMockFlow.imageStage
      applying.applyFraction = 0.63
      applying.applyStartedAt = Date(timeIntervalSinceNow: -134)
      save(await page(applying), "applying")
      applying.applyStage = 5
      save(await page(applying, dark: true), "applying-firmware-dark")

      let finish = flow(.finish)
      save(await page(finish), "finish")
      finish.shutDown()
      save(await page(finish, dark: true), "finish-shut-down-dark")
    }
  }
#endif
