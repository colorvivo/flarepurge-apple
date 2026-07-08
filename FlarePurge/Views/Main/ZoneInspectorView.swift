import SwiftUI
import CloudflareKit

struct ZoneInspectorView: View {
    let zone: Zone

    var body: some View {
        ZoneDetailView(zone: zone)
            .id(zone.id)
    }
}
