// FineTune/Views/Rows/SonosRoomRow.swift
import SwiftUI

/// A row displaying a discovered Sonos room with 1-click group join/leave,
/// native FineTune mute, volume slider, and editable percentage controls.
struct SonosRoomRow: View {
    let room: SonosRoom
    let isInPrimaryGroup: Bool
    let canToggleGroup: Bool
    let groupHelpText: String
    let onToggleGroup: () -> Void
    let onVolumeChange: (Int) -> Void
    let onMuteToggle: (Bool) -> Void

    @State private var sliderValue: Double
    @State private var isEditing = false
    @State private var isUpdatingFromSonos = false
    @State private var suppressSliderAutoUnmute = false

    private var displayedPercentage: Int { Int(round(sliderValue * 100)) }
    private var showMutedIcon: Bool { room.isMuted || displayedPercentage == 0 }
    /// Conservative default restore level when unmuting a Sonos room from 0%.
    private let defaultUnmuteVolume: Double = 0.25

    init(
        room: SonosRoom,
        isInPrimaryGroup: Bool,
        canToggleGroup: Bool = false,
        groupHelpText: String? = nil,
        onToggleGroup: @escaping () -> Void = {},
        onVolumeChange: @escaping (Int) -> Void,
        onMuteToggle: @escaping (Bool) -> Void
    ) {
        self.room = room
        self.isInPrimaryGroup = isInPrimaryGroup
        self.canToggleGroup = canToggleGroup
        self.groupHelpText = groupHelpText ?? room.name
        self.onToggleGroup = onToggleGroup
        self.onVolumeChange = onVolumeChange
        self.onMuteToggle = onMuteToggle
        self._sliderValue = State(initialValue: Double(room.volume) / 100.0)
    }

    var body: some View {
        HStack(spacing: DesignTokens.Spacing.sm) {
            Button {
                if canToggleGroup {
                    onToggleGroup()
                }
            } label: {
                HStack(spacing: DesignTokens.Spacing.sm) {
                    DeviceBadge(
                        icon: nil,
                        isSelected: isInPrimaryGroup && !showMutedIcon,
                        fallbackSymbol: room.airPlayEnabled ? "hifispeaker.fill" : "hifispeaker.2.fill"
                    )

                    Text(room.name)
                        .font(DesignTokens.Typography.rowName)
                        .foregroundStyle(isInPrimaryGroup ? DesignTokens.Colors.textPrimary : DesignTokens.Colors.textSecondary)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!canToggleGroup)
            .help(groupHelpText)
            .accessibilityLabel(groupHelpText)

            MuteButton(isMuted: showMutedIcon, levelFraction: sliderValue) {
                if showMutedIcon {
                    if displayedPercentage == 0 {
                        suppressSliderAutoUnmute = room.isMuted
                        sliderValue = defaultUnmuteVolume
                    }
                    if room.isMuted {
                        onMuteToggle(false)
                    }
                } else {
                    onMuteToggle(true)
                }
            }

            LiquidGlassSlider(
                value: $sliderValue,
                onEditingChanged: { editing in
                    isEditing = editing
                }
            )
            .opacity(showMutedIcon ? 0.5 : 1.0)
            .onChange(of: sliderValue) { _, newValue in
                if isUpdatingFromSonos {
                    isUpdatingFromSonos = false
                    return
                }
                let newPercent = Int(round(newValue * 100))
                onVolumeChange(newPercent)
                if suppressSliderAutoUnmute {
                    suppressSliderAutoUnmute = false
                    return
                }
                if room.isMuted && newPercent > 0 {
                    onMuteToggle(false)
                }
            }
            .scrollWheelStep($sliderValue, in: 0.0...1.0)

            EditablePercentage(
                percentage: Binding(
                    get: { Int(round(sliderValue * 100)) },
                    set: { sliderValue = Double($0) / 100.0 }
                ),
                range: 0...100
            )
        }
        .frame(height: DesignTokens.Dimensions.rowContentHeight)
        .hoverableRow()
        .onChange(of: room.volume) { _, newVolume in
            guard !isEditing else { return }
            let target = Double(newVolume) / 100.0
            guard abs(target - sliderValue) > 0.005 else { return }
            isUpdatingFromSonos = true
            sliderValue = target
        }
    }
}
