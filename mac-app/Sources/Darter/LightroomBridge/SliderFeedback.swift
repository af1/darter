import Foundation

struct SliderReading: Equatable {
    let isMask: Bool
    let sequence: Int
    let param: String
    let value: Double
    let minimum: Double
    let maximum: Double

    init?(_ line: String, hold: WheelHold) {
        guard line.last == "\n" else { return nil }
        let fields = line.dropLast().split(separator: "\t")
        guard fields.count == 5 else { return nil }
        let token = fields[0].split(separator: ":")
        let param = hold.slider.paramName
        let expected = param == "CropAngle" ? "straightenAngle" : param
        let local = fields[1] == "local_" + param
        guard token.count == 2, token[0] == hold.session,
              let sequence = Int(token[1]), sequence > 0,
              sequence <= hold.sequence,
              fields[1] == expected || local,
              let value = Double(fields[2]), value.isFinite,
              let minimum = Double(fields[3]), minimum.isFinite,
              let maximum = Double(fields[4]), maximum.isFinite, maximum > minimum else { return nil }
        self.isMask = local
        self.sequence = sequence
        self.param = param
        self.value = value
        self.minimum = minimum
        self.maximum = maximum
    }

    var fraction: Double { min(1, max(0, (value - minimum) / (maximum - minimum))) }

    var label: String {
        if param == "ZoomCrop" { return String(format: "%.0f%%", value) }
        if param == "Temperature" && maximum > 100 { return String(format: "%.0f K", value) }
        if param == "CropAngle" { return String(format: "%+.2f°", value) }
        if param == "Exposure" { return String(format: "%+.2f", value) }
        return value.formatted(.number.precision(.fractionLength(0...2)).sign(strategy: .always(includingZero: false)))
    }
}

/// The plug-in truncates and writes the same file. Watch its descriptor
/// instead of polling, and ignore incomplete writes.
final class SliderFeedback {
    private let source: DispatchSourceFileSystemObject

    init?(url: URL = PresetStore.fileURL.deletingLastPathComponent().appendingPathComponent("slider.tsv"), receive: @escaping (String) -> Void) {
        let fd = open(url.path, O_RDONLY | O_CREAT | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard fd >= 0 else { return nil }
        source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .extend], queue: .main)
        source.setCancelHandler { close(fd) }
        source.setEventHandler {
            var bytes = [UInt8](repeating: 0, count: 256)
            let count = pread(fd, &bytes, bytes.count, 0)
            if count > 0, count < bytes.count, let line = String(bytes: bytes.prefix(count), encoding: .utf8) {
                receive(line)
            }
        }
        source.resume()
    }

    deinit { source.cancel() }
}
