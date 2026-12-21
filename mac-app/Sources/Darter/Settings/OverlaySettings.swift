import SwiftUI

struct OverlaySettings: View {
    @ObservedObject var viewModel: SettingsViewModel
    @StateObject private var preview = ToastState()

    private func setting<T>(_ path: WritableKeyPath<ToastOptions, T>) -> Binding<T> {
        Binding(get: { viewModel.config.toast[keyPath: path] }, set: {
            viewModel.config.toast[keyPath: path] = $0
            viewModel.commit()
        })
    }

    var body: some View {
        Form {
            Section("Mouse Wheel Mode") {
                Toggle("Show adjustment toast", isOn: setting(\.visible))
                VStack {
                    SliderReadout(options: viewModel.config.toast, name: "Exposure", state: preview, preview: true)
                }
                .frame(maxWidth: .infinity, minHeight: 100)
                .background(.gray.opacity(0.3), in: RoundedRectangle(cornerRadius: 10))
                .opacity(viewModel.config.toast.visible ? 1 : 0.35)
                Group {
                    control("Height from bottom", \.verticalPosition, 0.05...0.95)
                    control("Size", \.size, 0.75...1.5)
                    control("Background opacity", \.opacity, 0.3...1)
                }
                .disabled(!viewModel.config.toast.visible)
                Button("Restore Toast Defaults") {
                    viewModel.config.toast = ToastOptions()
                    viewModel.commit()
                }
            }
        }
        .formStyle(.grouped)
    }

    private func control(_ title: String, _ path: WritableKeyPath<ToastOptions, Double>, _ range: ClosedRange<Double>) -> some View {
        HStack {
            Text(title)
            Spacer()
            Slider(value: setting(path), in: range, step: 0.01)
                .accessibilityLabel(title).frame(width: 220)
            Text(viewModel.config.toast[keyPath: path].formatted(.percent.precision(.fractionLength(0))))
                .monospacedDigit().frame(width: 55, alignment: .trailing)
        }
    }
}
