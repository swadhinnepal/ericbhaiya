import SwiftUI

// MARK: - The big 3D airflow picture (what the Results screen leads with)
//
// A 3D, CFD-style picture of tonight's airflow around the house (Heme v2 board):
//   - glowing streamlines: orange = generator exhaust (cools to peach as it mixes, never white),
//     flowing white ... grey = outdoor air coming from upwind
//   - an arrow through every window and door: pointing IN where outdoor air comes in
//     (coloured by how much CO that air carries: cool white ... orange), pointing OUT where
//     indoor air leaves
//   - violet arrows in the archways and hallways: air moving between rooms, never from outdoors
//   - a CO glow on the ground (faint white = lower CO ... orange = higher CO)
//   - see-through rooms tinted by their answer, with "Name · ppm" labels in the answer colour
//   - one dashed amber line 20 ft (6.1 m) from the house outline all the way around (the CPSC
//     distance, measured from the house with its garage, not from the windows and doors)
// Drag to orbit, pinch to zoom. With Reduce Motion on, the picture stands still.
//
// The scene itself lives in HouseScene3D; this view only chooses the options and the overlays.

struct Airflow3DView: View {
    @EnvironmentObject var state: AppState
    var showZone = false
    /// False when the view is off screen or the app is in the background: stop drawing.
    var isActive = true
    /// Reduce Motion: the dashes, beads and arrows stand still (a still picture). Read here too, so
    /// switching it in Settings updates the scene at once (HouseScene3D also reads it itself).
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HouseScene3D(inputs: state.airflowInputs, options: options)
            .background(Theme.background)
            // Heme v2: the scene sits open on the black page, no boxed card around it.
            .clipShape(RoundedRectangle(cornerRadius: Theme.Corner.card))
            .overlay(alignment: .topLeading) {
                VStack(alignment: .leading, spacing: Theme.Space.xs) {
                    // Must stay: the lines and the ground glow are a picture of the idea, not the CO calculation.
                    Tag(text: "AIRFLOW AND GLOW ARE ILLUSTRATIVE", color: Theme.dim)
                        .background(Capsule().fill(Theme.background.opacity(0.7)))
                    Tag(text: scanModeText, color: Theme.ice)
                        .background(Capsule().fill(Theme.background.opacity(0.7)))
                }
                .padding(Theme.Space.sm)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
            .overlay(alignment: .bottomTrailing) {
                MonoCaption("drag to orbit · pinch to zoom")
                    .shadow(color: Theme.background, radius: 3)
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
        // The capped answer Results shows (AppState.shownPrediction), so VoiceOver never hears a
        // level or number the headline no longer gives.
        let answer = state.shownPrediction
        let rooms = answer?.rooms.count ?? 0
        let worst = answer?.rooms.first
        var text = "3D airflow picture: your house, the generator in the yard, and glowing lines for tonight's air. The lines and the ground glow are an illustration, not Heme's calculation; the room colours are Heme's answer."
        // The same words as the scene's wind tag when the answer is a worst-of-directions sweep.
        if let swept = NorthSafety.sceneWeather(state.weather, sweptWind: state.prediction?.sweptWind,
                                                house: state.house).sweep {
            text += " " + swept.spokenSentence
        }
        if let worst = worst, rooms > 0, let overall = answer?.overall {
            // No number on Warning (or while a new answer is worked out, which is Warning too):
            // the same rule as the screen, SafetyRules.showsRoomPPM.
            if SafetyRules.showsRoomPPM(room: worst.level, overall: overall) {
                text += " The room with the most predicted CO is \(worst.name), at \(PPMText.spoken(worst.peakPPM))."
            } else {
                text += " The room with the most predicted CO is \(worst.name). No number is shown on Warning."
            }
        }
        return text
    }

    private var options: HouseSceneOptions {
        var o = HouseSceneOptions()
        o.showZone = showZone
        o.camera = .orbit
        o.quality = .full
        o.isActive = isActive
        o.reduceMotion = reduceMotion
        return o
    }

    /// Which kind of scan the plan came from: it decides which openings lead outdoors.
    private var scanModeText: String {
        if state.usingDemoHouse { return "DEMO HOUSE" }
        return state.house.scanMode == .indoor ? "INDOOR SCAN" : "OUTDOOR SCAN"
    }
}
