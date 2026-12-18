import SwiftUI

// MARK: - The big 3D airflow picture (what the Results screen leads with)
//
// A 3D, CFD-style picture of tonight's airflow around the house:
//   - glowing streamlines: orange = generator exhaust (fades to ice blue as it mixes),
//     faint ice blue = outdoor air coming from upwind
//   - an arrow through every window and door: pointing IN where outdoor air comes in
//     (coloured by how much CO that air carries), pointing OUT where indoor air leaves
//   - violet arrows in the archways and hallways: air moving between rooms, never from outdoors
//   - a coloured CO field on the ground (blue = lower CO ... red = higher CO)
//   - see-through rooms tinted by their predicted ppm, with name and ppm labels
//   - dashed amber rings: 20 ft (6.1 m) around every opening that leads outside (CPSC distance)
// Drag to orbit, pinch to zoom.
//
// The scene itself lives in HouseScene3D; this view only chooses the options and the overlays.

struct Airflow3DView: View {
    @EnvironmentObject var state: AppState
    var showZone = false
    /// False when the view is off screen or the app is in the background: stop drawing.
    var isActive = true

    var body: some View {
        HouseScene3D(inputs: state.airflowInputs, options: options)
            .background(Theme.background)
            .clipShape(RoundedRectangle(cornerRadius: Theme.Corner.card))
            .overlay(RoundedRectangle(cornerRadius: Theme.Corner.card).stroke(Theme.hairline, lineWidth: 0.5))
            .overlay(alignment: .topLeading) {
                VStack(alignment: .leading, spacing: Theme.Space.xs) {
                    Tag(text: "ILLUSTRATIVE FLOW · PLACEHOLDER", color: Theme.amber)
                    Tag(text: scanModeText, color: Theme.ice)
                }
                .padding(Theme.Space.xs)
                .background(RoundedRectangle(cornerRadius: Theme.Corner.small)
                    .fill(Theme.background.opacity(0.65)))
                .padding(Theme.Space.sm)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
            .overlay(alignment: .bottomTrailing) {
                Text("drag to orbit · pinch to zoom")
                    .font(.gsTag)
                    .foregroundStyle(Theme.dim)
                    .padding(Theme.Space.sm)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            // VoiceOver cannot look inside a 3D scene, so say what it shows.
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(sceneDescription))
            .accessibilityHint(Text("Drag to turn the view, pinch to zoom"))
    }

    /// A sentence describing the picture, for VoiceOver.
    private var sceneDescription: String {
        let rooms = state.prediction?.rooms.count ?? 0
        let worst = state.prediction?.rooms.first
        var text = "3D airflow picture: your house, the generator in the yard, and glowing lines for tonight's air."
        if let worst = worst, rooms > 0 {
            text += " The room with the most predicted CO is \(worst.name), at \(Int(worst.peakPPM)) parts per million."
        }
        return text
    }

    private var options: HouseSceneOptions {
        var o = HouseSceneOptions()
        o.showZone = showZone
        o.camera = .orbit
        o.quality = .full
        o.isActive = isActive
        return o
    }

    /// Which kind of scan the plan came from: it decides which openings lead outdoors.
    private var scanModeText: String {
        if state.usingDemoHouse { return "DEMO HOUSE" }
        return state.house.scanMode == .indoor ? "INDOOR SCAN" : "OUTDOOR SCAN"
    }
}
