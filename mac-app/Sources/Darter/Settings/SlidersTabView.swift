import SwiftUI

struct SlidersTabView: View {
    @ObservedObject var viewModel: SettingsViewModel

    var body: some View {
        Form {
            Section {
                Picker("Slider Mode", selection: Binding(
                    get: { viewModel.config.sliderMode },
                    set: { viewModel.config.sliderMode = $0; viewModel.commit() }
                )) {
                    Text("Dual Key Mode").tag(SliderMode.dualKey)
                    Text("Mouse Wheel Mode").tag(SliderMode.mouseWheel)
                }
                .pickerStyle(.segmented)
                Text(viewModel.config.sliderMode == .dualKey
                     ? "In Develop, press Decrease or Increase to adjust a slider by its Amount."
                     : "In Develop, hold a key and scroll, drag left or right, or use the arrow keys. Middle-click to reset. A quick tap runs Lightroom’s usual shortcut.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if viewModel.config.sliderMode == .mouseWheel {
                Section("Scrolling") {
                    sensitivity("Mouse wheel", \.wheelSensitivity)
                    sensitivity("Trackpad", \.trackpadSensitivity)
                    Toggle("Reverse scroll direction", isOn: Binding(
                        get: { viewModel.config.reverseScroll },
                        set: { viewModel.config.reverseScroll = $0; viewModel.commit() }
                    ))
                }
            }

            Section("Activate") {
                Toggle(isOn: Binding(
                    get: { viewModel.config.masterEnabled },
                    set: { viewModel.config.masterEnabled = $0; viewModel.commit() }
                )) {
                    Text("Enabled (Shift + \(KeyCode.displayName(for: viewModel.config.masterToggleKey.keyCode)))")
                }
            }

            Section("Modifiers") {
                HStack {
                    Text("Smaller change: hold")
                    Picker("", selection: Binding(
                        get: { viewModel.config.smallMultiplierModifier },
                        set: { viewModel.config.smallMultiplierModifier = $0; viewModel.commit() }
                    )) {
                        ForEach(ModifierChoice.allCases, id: \.self) { Text($0.displayName) }
                    }
                    .labelsHidden()
                    .frame(width: 110)
                    Spacer()
                    Text("multiplier:")
                    MultiplierStepperField(value: Binding(
                        get: { viewModel.config.smallMultiplier },
                        set: { viewModel.config.smallMultiplier = $0; viewModel.commit() }
                    ), range: 0.1...0.9)
                }
                HStack {
                    Text("Larger change: hold")
                    Picker("", selection: Binding(
                        get: { viewModel.config.largeMultiplierModifier },
                        set: { viewModel.config.largeMultiplierModifier = $0; viewModel.commit() }
                    )) {
                        ForEach(ModifierChoice.allCases, id: \.self) { Text($0.displayName) }
                    }
                    .labelsHidden()
                    .frame(width: 110)
                    Spacer()
                    Text("multiplier:")
                    MultiplierStepperField(value: Binding(
                        get: { viewModel.config.largeMultiplier },
                        set: { viewModel.config.largeMultiplier = $0; viewModel.commit() }
                    ), range: 1.1...5)
                }

                Text("A modifier set to None (or not listed here) is never intercepted — combos like Option+S stay available to other apps.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Sliders") {
                Text("Each mode saves its own amounts. With a mask selected, compatible sliders adjust the mask.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Grid(alignment: .leading, horizontalSpacing: 32, verticalSpacing: 12) {
                    GridRow {
                        Text("Slider").bold()
                        Text("Amount").bold()
                        if viewModel.config.sliderMode == .mouseWheel {
                            Text("Hold Key").bold()
                        } else {
                            Text("Decrease").bold()
                            Text("Increase").bold()
                        }
                    }
                    ForEach(viewModel.config.sliders) { slider in
                        GridRow {
                            Text(slider.displayName)
                            TextField("", value: Binding(
                                get: { slider.step(for: viewModel.config.sliderMode) },
                                set: { viewModel.setAmount($0, for: slider) }
                            ), format: .number)
                            .textFieldStyle(.roundedBorder)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 70)
                            if viewModel.config.sliderMode == .mouseWheel {
                                KeyCaptureField(binding: Binding(
                                    get: { slider.wheelKey },
                                    set: { viewModel.setWheelKey($0, for: slider) }
                                ), stealPulse: viewModel.stolenPulses[SettingsViewModel.wheelSlot(slider)])
                            } else {
                                KeyCaptureField(binding: Binding(
                                    get: { slider.decreaseKey },
                                    set: { viewModel.setDecreaseKey($0, for: slider) }
                                ), stealPulse: viewModel.stolenPulses[SettingsViewModel.decSlot(slider)])
                                KeyCaptureField(binding: Binding(
                                    get: { slider.increaseKey },
                                    set: { viewModel.setIncreaseKey($0, for: slider) }
                                ), stealPulse: viewModel.stolenPulses[SettingsViewModel.incSlot(slider)])
                            }
                        }
                    }
                }
                .padding(.vertical, 4)
            }

        }
        .formStyle(.grouped)
    }

    private func sensitivity(_ title: String, _ key: WritableKeyPath<AppConfig, Double>) -> some View {
        HStack {
            Text(title)
            Spacer()
            Slider(value: Binding(
                get: { viewModel.config[keyPath: key] },
                set: { viewModel.config[keyPath: key] = $0; viewModel.commit() }
            ), in: 0.25...3, step: 0.25)
            .accessibilityLabel(title + " sensitivity")
            .frame(width: 190)
            Text(viewModel.config[keyPath: key].formatted() + "×")
                .monospacedDigit()
                .frame(width: 55, alignment: .trailing)
        }
    }
}
