// The size under the folder's name in the sunburst's center hole.

import SwiftUI
import NeodiskKit
import NeodiskAppModel

/// The folder's size on disk; with the toolbar's cloud toggle on, split from its cloud-only size, so neither number
/// passes for the other. A hole too small for the words marks the cloud half with the lists' cloud glyph.
struct SunburstCenterSize: View {
    let folder: FileNodeRecord
    let includeCloudOnly: Bool

    var body: some View {
        Group {
            if includeCloudOnly, folder.cloudOnlyLogicalSize > 0 {
                ViewThatFits(in: .horizontal) {
                    VStack(spacing: 1) {
                        ForEach(Self.lines(for: folder, includeCloudOnly: true), id: \.self) { Text(verbatim: $0) }
                    }
                    VStack(spacing: 1) {
                        Text(verbatim: NeodiskFormatters.size(folder.allocatedSize))
                        HStack(spacing: 3) {
                            Image(systemName: "cloud.fill")
                                .imageScale(.small)
                            Text(verbatim: NeodiskFormatters.size(folder.cloudOnlyLogicalSize))
                        }
                    }
                    // The hole narrows toward its bottom line.
                    .padding(.horizontal, 5)
                }
            } else {
                Text(verbatim: NeodiskFormatters.size(folder.allocatedSize))
            }
        }
        .neoFont(.callout)
        .monospacedDigit()
        .foregroundStyle(.secondary)
        .minimumScaleFactor(0.6)
    }

    static func lines(for folder: FileNodeRecord, includeCloudOnly: Bool) -> [String] {
        let onDisk = NeodiskFormatters.size(folder.allocatedSize)
        guard includeCloudOnly, folder.cloudOnlyLogicalSize > 0 else { return [onDisk] }
        return [
            String(
                format: NSLocalizedString("%@ on this Mac", comment: "Sunburst center: a folder's size on disk"),
                onDisk
            ),
            String(
                format: NSLocalizedString("%@ cloud-only", comment: "Sunburst center: a folder's size not downloaded"),
                NeodiskFormatters.size(folder.cloudOnlyLogicalSize)
            ),
        ]
    }
}
