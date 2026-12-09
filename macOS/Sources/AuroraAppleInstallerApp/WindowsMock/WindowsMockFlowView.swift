#if DEBUG
  import AppKit
  import AuroraInstallerUXCore
  import SwiftUI

  /// The Windows demo's pages, laid out like the installer's own: the
  /// masthead, one page column and the footer's buttons. Every page carries
  /// the demo banner.
  struct WindowsMockFlowView: View {
    @Bindable var flow: WindowsMockFlow
    var onChooseSystem: () -> Void = {}

    var body: some View {
      InstallerPageLayout(
        contentAlignment: .top, footerAlignment: flow.step == .applying ? .leading : .trailing,
        scrollsContent: flow.step == .space || flow.step == .eligibility
      ) {
        InstallerMasthead(
          device: flow.device, title: "Windows", titleNote: "Experimental demo")
      } content: {
        VStack(alignment: .leading, spacing: Space.l) {
          WindowsMockDemoBanner()
          page
        }
      } actions: {
        HStack(spacing: Space.l) { actions }
      }
      .foregroundStyle(InstallerTheme.text)
      .background(InstallerTheme.window)
      .onDisappear { flow.stop() }
    }

    @ViewBuilder private var page: some View {
      switch flow.step {
      case .eligibility: WindowsMockEligibilityPage(flow: flow)
      case .terms: WindowsMockTermsPage(flow: flow)
      case .download: WindowsMockDownloadPage(flow: flow)
      case .space: WindowsMockSpacePage(flow: flow)
      case .applying: WindowsMockApplyPage(flow: flow)
      case .finish: WindowsMockFinishPage(flow: flow)
      }
    }

    @ViewBuilder private var actions: some View {
      switch flow.step {
      case .eligibility:
        Button("Back", action: onChooseSystem).auroraSecondaryButton()
        Button(
          flow.eligibility.isEligible || !flow.bypassesEligibility
            ? "Continue" : "Continue Anyway (Preview)"
        ) { flow.go(to: .terms) }
        .auroraPrimaryButton().keyboardShortcut(.defaultAction)
        .disabled(!flow.canContinuePastEligibility)
      case .terms:
        Button("Back") { flow.go(to: .eligibility) }.auroraSecondaryButton()
        Button("Continue") { flow.go(to: .download) }
          .auroraPrimaryButton().keyboardShortcut(.defaultAction).disabled(!flow.agreed)
      case .download:
        Button("Cancel") { flow.go(to: .terms) }.auroraSecondaryButton()
      case .space:
        Button("Back") { flow.go(to: .terms) }.auroraSecondaryButton()
        Button("Apply Windows (Demo)") { flow.go(to: .applying) }
          .auroraPrimaryButton().keyboardShortcut(.defaultAction)
          .disabled(!flow.spaceAcknowledged || !flow.hasRoom)
      case .applying:
        Label(
          "Demo: no VM runs and nothing is written to the disk.",
          systemImage: "info.circle"
        )
        .font(InstallerTheme.detail).foregroundStyle(InstallerTheme.secondaryText)
      case .finish:
        VStack(alignment: .trailing, spacing: Space.xs) {
          HStack(spacing: Space.m) {
            Button("Done", action: onChooseSystem).auroraSecondaryButton()
            Button("Shut Down (Demo)") { flow.shutDown() }
              .auroraPrimaryButton().keyboardShortcut(.defaultAction)
          }
          if let note = flow.shutdownNote {
            Text(note).font(InstallerTheme.detail).foregroundStyle(InstallerTheme.secondaryText)
          }
        }
      }
    }
  }

  /// On every page: this is a demo, and nothing on the Mac changes.
  struct WindowsMockDemoBanner: View {
    var body: some View {
      HStack(alignment: .firstTextBaseline, spacing: Space.s) {
        Image(systemName: "theatermasks.fill").foregroundStyle(InstallerTheme.caution)
          .accessibilityHidden(true)
        Text("Demo only.").font(InstallerTheme.badge)
          + Text(" This is a preview of a Windows install flow. Nothing is downloaded, written to a disk or changed on this Mac.")
          .font(InstallerTheme.detail)
      }
      .fixedSize(horizontal: false, vertical: true)
      .padding(.horizontal, Space.m).padding(.vertical, Space.s)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(
        RoundedRectangle(cornerRadius: InstallerTheme.controlRadius)
          .fill(InstallerTheme.caution.opacity(0.12)))
      .overlay(
        RoundedRectangle(cornerRadius: InstallerTheme.controlRadius)
          .strokeBorder(InstallerTheme.caution.opacity(0.35)))
      .accessibilityElement(children: .combine)
    }
  }

  // MARK: - 1. Eligibility

  struct WindowsMockEligibilityPage: View {
    let flow: WindowsMockFlow
    private var result: WindowsMockEligibility { flow.eligibility }

    var body: some View {
      VStack(alignment: .leading, spacing: Space.l) {
        HStack(alignment: .firstTextBaseline, spacing: Space.s) {
          Image(
            systemName: result.isEligible ? "checkmark.circle.fill" : "xmark.octagon.fill"
          )
          .foregroundStyle(result.isEligible ? InstallerTheme.success : InstallerTheme.danger)
          .accessibilityHidden(true)
          Text(result.headline).font(InstallerTheme.title).accessibilityAddTraits(.isHeader)
        }
        Text(WindowsMockEligibility.requirement)
          .font(InstallerTheme.body).foregroundStyle(InstallerTheme.secondaryText)
          .fixedSize(horizontal: false, vertical: true)
        Panel {
          if let name = result.macName {
            Text(name).font(InstallerTheme.heading)
          }
          ForEach(result.checks) { check in
            HStack(alignment: .firstTextBaseline, spacing: Space.m) {
              mark(check.status).frame(width: 18)
              Text(check.label).foregroundStyle(InstallerTheme.secondaryText)
                .frame(width: 70, alignment: .leading)
              VStack(alignment: .leading, spacing: Space.xxs) {
                Text(check.value).font(InstallerTheme.technical).textSelection(.enabled)
                Text("Needs \(check.expected)").font(InstallerTheme.caption)
                  .foregroundStyle(InstallerTheme.secondaryText)
              }
              Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)
          }
          Text(
            "Read just now from this Mac: hw.targettype, hw.model, the device tree (IODeviceTree:/ and /arm-io) and sw_vers."
          )
          .auroraHelpText()
        }
        if !result.isEligible {
          if flow.bypassesEligibility {
            CautionCallout(
              text:
                "Preview override is on (--windows-mock-any-mac or AURORA_WINDOWS_MOCK_ANY_MAC=1): this Mac failed the check, but the demo continues so the remaining screens can be seen.",
              systemImage: "eye.trianglebadge.exclamationmark.fill")
          } else {
            Text(
              result.deviceSupported
                ? "Update or reinstall macOS 27.2 or 27.2.1 to use the Windows demo."
                : "The Windows demo is offered only on the 13-inch MacBook Air with M5."
            )
            .font(InstallerTheme.body).fixedSize(horizontal: false, vertical: true)
          }
        } else if flow.bypassesEligibility {
          Label(
            "The preview override is on, but this Mac passes the check without it.",
            systemImage: "info.circle"
          )
          .font(InstallerTheme.detail).foregroundStyle(InstallerTheme.secondaryText)
        }
      }
    }

    @ViewBuilder private func mark(_ status: WindowsMockEligibility.Status) -> some View {
      switch status {
      case .pass:
        Image(systemName: "checkmark.circle.fill").foregroundStyle(InstallerTheme.success)
      case .fail:
        Image(systemName: "xmark.circle.fill").foregroundStyle(InstallerTheme.danger)
      case .unknown:
        Image(systemName: "questionmark.circle.fill").foregroundStyle(InstallerTheme.caution)
      }
    }
  }

  // MARK: - 2. Terms

  struct WindowsMockTermsPage: View {
    @Bindable var flow: WindowsMockFlow

    static let placeholder = """
      PLACEHOLDER — NOT THE LICENSE TEXT

      Microsoft Windows is licensed, not sold, under the Microsoft Software License Terms. Those terms, as published by Microsoft for the Windows edition you install, apply to your use of Windows. The real installer will show the full license terms here, unchanged, before anything is downloaded.

      Windows on Apple silicon through Aurora is experimental. It is not provided, supported or endorsed by Microsoft or Apple. Drivers, firmware (aura and Mu) and the boot chain are developed by Aurora Silicon and may be incomplete: some hardware may not work, and an update to macOS or to the firmware may stop Windows from starting.

      You are responsible for having a Windows license and a current backup of this Mac.

      Windows is a trademark of the Microsoft group of companies.
      """

    var body: some View {
      VStack(alignment: .leading, spacing: Space.l) {
        Text("Windows license terms").font(InstallerTheme.title)
        Text("Read and agree to the terms to continue, as with any system Aurora Installer installs.")
          .font(InstallerTheme.body).foregroundStyle(InstallerTheme.secondaryText)
        ScrollView {
          Text(Self.placeholder)
            .font(InstallerTheme.detail).textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Space.l)
        }
        .frame(height: 230)
        .background(
          RoundedRectangle(cornerRadius: InstallerTheme.cardRadius).fill(InstallerTheme.card))
        .overlay(
          RoundedRectangle(cornerRadius: InstallerTheme.cardRadius)
            .strokeBorder(InstallerTheme.separator))
        Toggle(isOn: $flow.agreed) {
          VStack(alignment: .leading, spacing: Space.xxs) {
            Text("I agree to the Microsoft Software License Terms.")
            Text("I understand Windows support is experimental.")
          }
        }
        .toggleStyle(.checkbox).font(InstallerTheme.body)
      }
    }
  }

  // MARK: - 3. Download

  struct WindowsMockDownloadPage: View {
    let flow: WindowsMockFlow

    private var fraction: Double {
      Double(flow.downloadedBytes) / Double(WindowsMockFlow.imageBytes)
    }

    var body: some View {
      VStack(spacing: Space.xl) {
        VStack(spacing: Space.s) {
          Text("Downloading Windows").font(InstallerTheme.title)
          Text(flow.verifying ? "Verifying the image…" : WindowsMockFlow.imageName)
            .font(InstallerTheme.body).foregroundStyle(.secondary)
        }
        VStack(spacing: Space.s) {
          ProgressTrack(fraction: flow.verifying ? nil : fraction)
          HStack {
            Text(
              "\(PlainLanguage.bytes(flow.downloadedBytes)) of \(PlainLanguage.bytes(WindowsMockFlow.imageBytes))"
            )
            Spacer()
            Text("\(Int(fraction * 100))%").monospacedDigit()
          }
          .font(InstallerTheme.detail).foregroundStyle(.secondary)
        }
        Label(
          "Simulated: no network request is made and nothing is saved.",
          systemImage: "network.slash"
        )
        .font(InstallerTheme.detail).foregroundStyle(InstallerTheme.secondaryText)
      }
      .frame(maxWidth: 420)
      .frame(maxWidth: .infinity)
      .padding(.top, Space.xxl)
    }
  }

  // MARK: - 4. Space and partitions

  struct WindowsMockSpacePage: View {
    @Bindable var flow: WindowsMockFlow

    var body: some View {
      VStack(alignment: .leading, spacing: Space.l) {
        Text("Choose space for Windows").font(InstallerTheme.title)
        HStack(alignment: .top) {
          capacity("macOS", bytes: flow.macOSBytes, highlighted: false)
          Spacer()
          capacity("Windows", bytes: flow.windowsBytes, highlighted: true)
        }
        DiskBar(
          macOSBytes: flow.macOSBytes, auroraBytes: flow.shareBytes,
          onAdjustAuroraFraction: flow.hasRoom ? { flow.setWindowsShare($0) } : nil,
          onCommitAuroraFraction: flow.hasRoom ? { flow.setWindowsShare($0) } : nil,
          auroraLabel: "Windows")
        Text(
          "\(PlainLanguage.bytes(flow.disk.availableBytes)) free in macOS now. macOS keeps at least \(PlainLanguage.bytes(WindowsMockFlow.macOSHeadroomBytes)) free. Windows needs at least \(PlainLanguage.bytes(WindowsMockFlow.minimumWindowsBytes))."
        )
        .auroraHelpText()
        if !flow.hasRoom {
          CautionCallout(
            text:
              "There isn’t enough free space for Windows. Free up space in macOS, then check again.")
        }
        VStack(alignment: .leading, spacing: Space.s) {
          Text("Partitions to create").font(InstallerTheme.sectionLabel)
            .foregroundStyle(.secondary)
          Grid(alignment: .leading, horizontalSpacing: Space.l, verticalSpacing: Space.s) {
            ForEach(flow.partitions) { partition in
              GridRow {
                Text(partition.name).font(InstallerTheme.label)
                Text(partition.role).foregroundStyle(InstallerTheme.secondaryText)
                Text(partition.format).foregroundStyle(InstallerTheme.secondaryText)
                Text(PlainLanguage.bytes(partition.bytes)).monospacedDigit()
                  .gridColumnAlignment(.trailing)
              }
              .font(InstallerTheme.detail)
            }
          }
          .padding(Space.l)
          .frame(maxWidth: .infinity, alignment: .leading)
          .background(
            RoundedRectangle(cornerRadius: InstallerTheme.cardRadius).fill(InstallerTheme.card))
          .overlay(
            RoundedRectangle(cornerRadius: InstallerTheme.cardRadius)
              .strokeBorder(InstallerTheme.separator))
          Text(
            "macOS is made smaller to make room. Shown only: this demo never runs diskutil or changes a partition."
          )
          .auroraHelpText()
        }
        Toggle(isOn: $flow.spaceAcknowledged) {
          VStack(alignment: .leading, spacing: Space.xxs) {
            Text("I have a current backup, and I approve resizing the disk.")
            Text("I understand support for Windows is experimental.")
          }
        }
        .toggleStyle(.checkbox).font(InstallerTheme.body).disabled(!flow.hasRoom)
      }
    }

    private func capacity(_ title: String, bytes: UInt64, highlighted: Bool) -> some View {
      VStack(alignment: highlighted ? .trailing : .leading, spacing: Space.xs) {
        Text(title).font(InstallerTheme.detail).foregroundStyle(.secondary)
        Text(PlainLanguage.bytes(bytes)).font(InstallerTheme.display).monospacedDigit()
          .foregroundStyle(highlighted ? InstallerTheme.accent : InstallerTheme.text)
      }
    }
  }

  // MARK: - 5. Applying

  struct WindowsMockApplyPage: View {
    let flow: WindowsMockFlow
    private let stages = WindowsMockFlow.applyStages

    var body: some View {
      VStack(alignment: .leading, spacing: Space.xl) {
        VStack(alignment: .leading, spacing: Space.s) {
          Text("Applying Windows").font(InstallerTheme.title).accessibilityAddTraits(.isHeader)
          Text("Step \(min(flow.applyStage + 1, stages.count)) of \(stages.count)")
            .font(InstallerTheme.body).foregroundStyle(.secondary)
        }
        VStack(alignment: .leading, spacing: Space.s + Space.xxs) {
          ForEach(Array(stages.enumerated()), id: \.offset) { index, stage in
            HStack(alignment: .top, spacing: Space.m) {
              mark(index).frame(width: 18, height: 18).accessibilityHidden(true)
              VStack(alignment: .leading, spacing: Space.xxs) {
                Text(stage.title)
                  .font(InstallerTheme.body.weight(index == flow.applyStage ? .medium : .regular))
                  .foregroundStyle(
                    index <= flow.applyStage ? InstallerTheme.text : InstallerTheme.secondaryText)
                if index == flow.applyStage {
                  Text(detail(index, stage.detail)).font(InstallerTheme.detail)
                    .foregroundStyle(.secondary)
                }
              }
            }
            .accessibilityElement(children: .combine)
          }
        }
        TimelineView(.periodic(from: flow.applyStartedAt, by: 1)) { context in
          let seconds = max(0, Int(context.date.timeIntervalSince(flow.applyStartedAt)))
          Text(String(format: "%d:%02d elapsed", seconds / 60, seconds % 60)).monospacedDigit()
            .font(InstallerTheme.detail).foregroundStyle(.secondary)
        }
        InstallerDetailsButton(
          title: "Show VM console",
          text: flow.vmConsole.isEmpty ? "No output yet." : flow.vmConsole.joined(separator: "\n"))
      }
      .padding(.vertical, Space.m)
    }

    private func detail(_ index: Int, _ text: String) -> String {
      index == WindowsMockFlow.imageStage
        ? text + " \(Int(flow.applyFraction * 100))%" : text
    }

    @ViewBuilder private func mark(_ index: Int) -> some View {
      if index < flow.applyStage {
        Image(systemName: "checkmark.circle.fill").imageScale(.large)
          .foregroundStyle(InstallerTheme.success)
      } else if index == flow.applyStage {
        NativeSpinner().controlSize(.small)
      } else {
        Image(systemName: "circle").imageScale(.large).foregroundStyle(.tertiary)
      }
    }
  }

  // MARK: - 6. Finish

  struct WindowsMockFinishPage: View {
    let flow: WindowsMockFlow

    private var steps: [RecoveryStep] {
      [
        RecoveryStep(
          number: 1, title: "Click Shut Down", detail: "Save your work first."),
        RecoveryStep(
          number: 2, title: "Hold the power button",
          detail: flow.device.powerButtonGuide.holdInstruction),
        RecoveryStep(
          number: 3, title: "Finish installation",
          detail: "Choose “Windows”, then Finish Installation, and sign in with your macOS account."),
        RecoveryStep(
          number: 4, title: "Set up Windows",
          detail: "Your Mac restarts into Windows Setup. Choose your region, keyboard and account."),
      ]
    }

    var body: some View {
      VStack(alignment: .leading, spacing: Space.l) {
        Text("Finish setup in Recovery").font(InstallerTheme.title)
        HStack(spacing: Space.xl) {
          let guide = flow.device.powerButtonGuide
          if let name = guide.assetName,
            let url = Bundle.main.url(forResource: name, withExtension: "png"),
            let image = NSImage(contentsOf: url)
          {
            Image(nsImage: image).resizable().interpolation(.high).scaledToFit()
              .frame(width: 242, height: 160).accessibilityLabel(guide.location)
          } else {
            VStack(spacing: Space.m) {
              Image(systemName: "power").font(.system(size: 64, weight: .light))
                .accessibilityHidden(true)
              Text(guide.location).font(InstallerTheme.detail).multilineTextAlignment(.center)
            }.frame(width: 242, height: 160)
          }
          VStack(alignment: .leading, spacing: Space.s) {
            ForEach(steps) { RecoveryStepRow(step: $0) }
          }
          .frame(maxWidth: .infinity, alignment: .leading)
        }
        CautionCallout(
          text:
            "Demo: nothing was installed. If you restart now, your Mac starts macOS as usual.")
      }
    }
  }
#endif
