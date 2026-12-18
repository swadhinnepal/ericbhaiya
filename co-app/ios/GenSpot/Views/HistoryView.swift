import SwiftUI
import Charts

/// The History tab: the watched generator spot checked hourly while Heme is open, plus every prediction the
/// user asked for (by tapping "Predict CO"), over a day, a week or a month. Heme v2 look, laid
/// out like eric's "test score history" screenshot: a title, a room picker capsule, a
/// Day / Week / Month control, the highest predicted peak as one big number, a line chart (solid
/// for checked hours, dashed for forecast hours, dots in the answer's colour, larger dots for the
/// user's own predictions, Warning as yellow bars in a row under the ppm scale with no number),
/// then the predictions as plain rows. Levels are the ones shown NOW: a forecast hour that is too
/// old or too far ahead is never shown as Lower risk (PredictionRecord.forecastCap).
///
/// Heme has NO CO sensor. Every point here is a PREDICTION, never a reading, and nothing here
/// ever says "safe". The data lives in PredictionHistory (saved on this phone only).
struct HistoryView: View {
    @EnvironmentObject var state: AppState
    @ObservedObject var history: PredictionHistory

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    /// Big text (Dynamic Type): a few side-by-side rows stack at the accessibility sizes.
    @Environment(\.dynamicTypeSize) private var textSize
    /// The room the chart shows. "" = All rooms (the worst room in each prediction).
    @AppStorage("heme.history.room") private var roomChoice: String = ""
    @State private var range: HistoryRange = .day
    @State private var confirmClear = false
    /// "Keep screen on while watching" (GenSpotApp applies it: only while Heme is in the foreground).
    @AppStorage(KeepScreenOn.storageKey) private var keepScreenOn = false
    @Namespace private var pillSpace

    /// Written out by hand: the private properties above would otherwise make Swift's own
    /// initialiser private, and RootView could not build this view.
    init(history: PredictionHistory) {
        self._history = ObservedObject(wrappedValue: history)
    }

    var body: some View {
        // Everything the screen shows is worked out once here, then handed down.
        let calendar = Calendar.current
        let now = Date()
        let window = range.window(now: now, calendar: calendar)
        let ticks = range.ticks(start: window.start, calendar: calendar)
        let names = history.roomNames
        let room = selectedRoom(in: names)
        let points = historyPoints(from: window.start, to: window.end, room: room, now: now)
        // The worst answer first (High risk, then Warning, then Lower risk), then the highest ppm.
        let peak = points.max(by: historyPeakBefore)
        // Only points that show a number set the ppm scale: Warning is never placed on it.
        let yStep = historyYStep(HistoryChartRules.scaleTop(ppms: points.map { $0.ppm },
                                                            levels: points.map { $0.scaleLevel }))
        let hourly = points.filter { $0.isHourly }
        let taps = points.filter { !$0.isHourly }
        let linePoints = historyLinePoints(hourly)
        let listed = historyListPoints(points, now: now)

        return ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.lg) {
                ScreenTitle(title: "History", caption: "PREDICTIONS · NOT SENSOR READINGS")

                if !state.isModelAvailable {
                    // No green while the model is down (historyPoints caps Lower risk at Warning).
                    Text("Heme's model didn't load, so it can't check spots now. Past Lower risk answers are shown as Warning.")
                        .font(.system(.footnote))
                        .foregroundStyle(Theme.dim)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if points.contains(where: { $0.sharedWallNote != nil }) {
                    // Past Lower risk answers for a spot now past a shared wall are shown as Warning.
                    Text(GreenGates.sharedWallSpotReason)
                        .font(.system(.footnote))
                        .foregroundStyle(Theme.dim)
                        .fixedSize(horizontal: false, vertical: true)
                }

                roomPicker(names: names, room: room)

                rangePicker

                summary(peak: peak, room: room)
                    .padding(.top, Theme.Space.xs)

                VStack(alignment: .leading, spacing: Theme.Space.sm) {
                    chart(points: points, linePoints: linePoints, hourly: hourly, taps: taps,
                          peak: peak, now: now, start: window.start, end: window.end,
                          ticks: ticks, yStep: yStep)
                    if !points.isEmpty {
                        legend
                    }
                }

                list(points: listed, room: room)

                if state.hasWatchedSpot || keepScreenOn {
                    keepScreenOnToggle
                }

                footer

                QuietLink(title: "How Heme stays cautious",
                          hint: "Opens the page with alert limits and deleting your data") {
                    state.step = .safety
                }
                .padding(.leading, -Theme.Space.md)    // line the text up with the column
            }
            .padding(.horizontal, Theme.Space.xl)
            .padding(.vertical, Theme.Space.xl)
        }
        // The CO alarm reminder pinned above the scrolling content, so it never scrolls away.
        .alarmInset(.top)
        .background(alignment: .top) {
            TopGlow().ignoresSafeArea()
        }
        .confirmationDialog("Clear all saved predictions?",
                            isPresented: $confirmClear,
                            titleVisibility: .visible) {
            Button("Clear all predictions", role: .destructive) {
                history.clear()
                roomChoice = ""
            }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("This deletes every prediction saved on this phone. It can't be undone.")
        }
    }

    // MARK: - Data

    /// The chosen room, or nil for All rooms (also when the saved room is no longer in History).
    private func selectedRoom(in names: [String]) -> String? {
        guard !roomChoice.isEmpty, names.contains(roomChoice) else { return nil }
        return roomChoice
    }

    /// One point per record (hourly checks and the user's own predictions) in [start, end),
    /// oldest first. Records that don't have the chosen room are skipped. Each level is the one
    /// shown at `now` (PredictionRecord.level(forRoom:now:)): an old or far-ahead forecast hour is
    /// never Lower risk, and carries a short note saying so. When the model didn't load
    /// (state.isModelAvailable false) no level is Lower risk either (PredictionRecord.modelDownCap).
    /// A record whose spot is now past a wall shared with a neighbor (in the plan in use now) is never
    /// Lower risk either, even when it was saved before the wall was marked shared
    /// (PredictionRecord.sharedWallCap; nothing changes for a house with no shared wall).
    /// Every row, the summary, the chart and VoiceOver read these levels, so they always agree.
    private func historyPoints(from start: Date, to end: Date, room: String?, now: Date) -> [HistoryPoint] {
        let modelAvailable = state.isModelAvailable
        // Empty for every detached house (no shared wall): then nothing below changes.
        let barriers = SharedWalls.barriers(state.house)
        return history.predictions(from: start, to: end).compactMap { (r: PredictionRecord) -> HistoryPoint? in
            guard let ppm = r.peak(forRoom: room) else { return nil }
            let pastWall = r.isSpotPastSharedWall(barriers: barriers)
            let saved = r.level(forRoom: room, now: now, modelAvailable: modelAvailable)
            let savedOverall = r.displayLevel(now: now, modelAvailable: modelAvailable)
            let level = PredictionRecord.sharedWallCap(saved, spotPastSharedWall: pastWall)
            let overall = PredictionRecord.sharedWallCap(savedOverall, spotPastSharedWall: pastWall)
            let wallCapped = level != saved || overall != savedOverall
            return HistoryPoint(record: r, ppm: SafetyRules.displayPPM(ppm),
                                level: level,
                                overall: overall,
                                capNote: r.forecastCapNote(forRoom: room, now: now),
                                sharedWallNote: wallCapped ? GreenGates.sharedWallSpotReason : nil)
        }
    }

    // MARK: - Room picker

    /// The screenshot's glass capsule ("Living room ⌄"). A menu of All rooms + every room in History.
    private func roomPicker(names: [String], room: String?) -> some View {
        let title = room ?? "All rooms"
        let selection = Binding<String>(get: { room ?? "" },
                                        set: { roomChoice = $0 })
        return Menu {
            Picker("Room", selection: selection) {
                Text("All rooms").tag("")
                ForEach(names, id: \.self) { name in
                    Text(name).tag(name)
                }
            }
        } label: {
            HStack(spacing: 6) {
                Text(title)
                    .font(.system(.subheadline))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.system(.caption).weight(.semibold))
                    .foregroundStyle(Theme.dim)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Capsule().fill(Color.white.opacity(0.06)))
            .overlay(Capsule().stroke(Color.white.opacity(0.14), lineWidth: 0.5))
            .frame(minHeight: 44)                       // easily 44 pt to tap
            .contentShape(Rectangle())
        }
        .accessibilityLabel(Text("Room: \(title)"))
        .accessibilityHint(Text("Chooses which room the chart shows. All rooms uses the highest room in each prediction."))
    }

    // MARK: - Day / Week / Month

    /// A glassy capsule track; the chosen segment is a lighter pill that slides across.
    private var rangePicker: some View {
        HStack(spacing: 0) {
            ForEach(HistoryRange.allCases) { r in
                rangeSegment(r)
            }
        }
        .padding(3)
        .background(Capsule().fill(Color.white.opacity(0.06)))
        .overlay(Capsule().stroke(Color.white.opacity(0.14), lineWidth: 0.5))
    }

    private func rangeSegment(_ r: HistoryRange) -> some View {
        let isOn = range == r
        return Button {
            guard range != r else { return }
            Haptics.selection()
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) {
                range = r
            }
        } label: {
            Text(r.rawValue)
                .font(.system(.subheadline).weight(isOn ? .semibold : .regular))
                .foregroundStyle(isOn ? Theme.text : Theme.dim)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background {
                    if isOn {
                        Capsule()
                            .fill(Color.white.opacity(0.16))
                            .shadow(color: Color.white.opacity(0.22), radius: 6)
                            .matchedGeometryEffect(id: "historyRangePill", in: pillSpace)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(Text(r.rawValue))
        .accessibilityHint(Text("Shows predictions from \(r.spokenSpan)"))
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    // MARK: - The big number

    /// "Today", the hourly-check status, the highest predicted peak in big type, its caption and
    /// its risk answer. With nothing in the range: a dash, a line saying so, and the way to make
    /// a prediction.
    private func summary(peak: HistoryPoint?, room: String?) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            Text(range.heading)
                .font(.system(.subheadline))
                .foregroundStyle(Theme.dim)
                .accessibilityAddTraits(.isHeader)

            // Before the first Predict CO, the empty state below already carries the hint.
            hourlyStatus(showHint: peak != nil)

            if let peak = peak {
                let showsNumber = peak.showsNumber
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    // Warning: the level word, never a number (SafetyRules.showsPPM).
                    Text(showsNumber ? PPMText.number(peak.ppm) : historyHiddenWord(peak))
                        .font(.gsHero)
                        .foregroundStyle(Theme.text)
                        .shadow(color: Color.white.opacity(0.28), radius: 10)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    if showsNumber {
                        Text(PPMText.isUnderOne(peak.ppm) ? "ppm · estimate" : "ppm")
                            .font(.gsLead)
                            .foregroundStyle(Theme.dim)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(peakSentence(peak, room: room)))

                Text(showsNumber ? "Highest predicted peak" : SafetyRules.hiddenPPMNote)
                    .font(.gsCaption)
                    .foregroundStyle(Theme.dim)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityHidden(true)

                riskLine(peak.level, detail: peakDetail(peak, room: room))
                    .padding(.top, 2)
                    .accessibilityHidden(true)
                if let note = peak.capNote {
                    capNoteText(note)
                        .accessibilityHidden(true)       // in peakSentence
                }
            } else {
                Text("—")
                    .font(.gsHero)
                    .foregroundStyle(Theme.faint)
                    .accessibilityHidden(true)
                Text(history.records.isEmpty ? "No predictions yet" : range.emptyLine)
                    .font(.gsHeadline)
                    .foregroundStyle(Theme.text)
                    .fixedSize(horizontal: false, vertical: true)
                Text(state.hasWatchedSpot ? "Tap Predict CO on the Place screen to add one." : historyHourlyHint)
                    .font(.gsCaption)
                    .foregroundStyle(Theme.dim)
                    .fixedSize(horizontal: false, vertical: true)
                GlowButton(title: "Place the generator",
                           hint: "Opens the Place screen, where you tap Predict CO") {
                    state.step = .place
                }
                .padding(.top, Theme.Space.sm)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// "CHECKED EVERY HOUR · LAST CHECK 2:00 PM" (or "CHECKING THE WIND…") with a small
    /// "Check now" link, an amber note when the last check didn't work, and before the first
    /// Predict CO a one-line hint (when `showHint`).
    private func hourlyStatus(showHint: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            if state.isCheckingHourly || state.hasWatchedSpot {
                // Side by side; at the accessibility text sizes the link goes under the line, so
                // the caption is never squeezed into a narrow column of broken words.
                if textSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: 0) {
                        hourlyStatusLine
                        checkNowLink
                            .padding(.leading, -Theme.Space.md)    // line the text up with the caption
                    }
                } else {
                    HStack(alignment: .center, spacing: Theme.Space.sm) {
                        hourlyStatusLine
                        Spacer(minLength: 0)
                        checkNowLink
                            .padding(.trailing, -Theme.Space.md)   // line the text up with the right edge
                    }
                }
                Text("Closed or locked: no new checks.")
                    .font(.gsCaption)
                    .foregroundStyle(Theme.dim)
                    .fixedSize(horizontal: false, vertical: true)
            } else if showHint {
                Text(historyHourlyHint)
                    .font(.gsCaption)
                    .foregroundStyle(Theme.dim)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let message = state.hourlyMessage {
                Text(message)
                    .font(.gsCaption)
                    .foregroundStyle(Theme.amber)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// "CHECKED EVERY HOUR · LAST CHECK 2:00 PM" or "CHECKING THE WIND…".
    private var hourlyStatusLine: some View {
        MonoCaption(state.isCheckingHourly ? "Checking the wind…" : hourlyCheckedLine)
            .accessibilityLabel(Text(state.isCheckingHourly
                                     ? "Checking the wind for the watched spot now."
                                     : hourlyCheckedSentence))
    }

    /// "Check now": runs this hour's check at once (dimmed while one is running).
    private var checkNowLink: some View {
        QuietLink(title: "Check now",
                  color: state.isCheckingHourly ? Theme.faint : Theme.ice,
                  hint: "Checks this hour's wind for the generator spot you last predicted, and updates History") {
            Haptics.tap()
            state.runHourlyCheck(force: true)
        }
        .disabled(state.isCheckingHourly)
    }

    /// "Checked hourly while Heme is open · Last check 2:00 PM" (MonoCaption uppercases it).
    private var hourlyCheckedLine: String {
        guard let last = state.lastHourlyCheck else { return "Checked hourly while Heme is open" }
        return "Checked hourly while Heme is open · Last check \(historyCheckTime(last))"
    }

    private var hourlyCheckedSentence: String {
        guard let last = state.lastHourlyCheck else { return "Checked hourly while Heme is open." }
        return "Checked hourly while Heme is open. Last check at \(historyCheckTime(last))."
    }

    /// A coloured dot and word for the answer, then a dim detail ("Kitchen · 9:41 PM").
    private func riskLine(_ level: RiskLevel?, detail: String) -> some View {
        HStack(alignment: .center, spacing: 6) {
            if let level = level {
                Circle()
                    .fill(Theme.color(for: level))
                    .frame(width: 7, height: 7)
                    .shadow(color: Theme.color(for: level), radius: 4)
                Text(historyRiskWord(level))
                    .foregroundStyle(Theme.color(for: level))
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !detail.isEmpty {
                Text(level == nil ? detail : "· \(detail)")
                    .foregroundStyle(Theme.dim)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .font(.gsCaption)
    }

    /// The room, kind and time of the peak, e.g. "Kitchen · 9:41 PM",
    /// "Kitchen · Hourly check · 2 PM" or "Kitchen · Forecast · 3 AM".
    private func peakDetail(_ p: HistoryPoint, room: String?) -> String {
        var parts: [String] = []
        if let name = room ?? p.record.worstRoom?.name { parts.append(name) }
        if p.isForecast {
            parts.append("Forecast")
        } else if p.isHourly {
            parts.append("Hourly check")
        }
        parts.append(pointTime(p))
        return parts.joined(separator: " · ")
    }

    private func peakSentence(_ p: HistoryPoint, room: String?) -> String {
        let showsNumber = p.showsNumber
        var s = showsNumber
            ? "Highest predicted peak \(range.spokenSpan): \(PPMText.spoken(p.ppm))"
            : "Worst answer \(range.spokenSpan)"
        if let name = room ?? p.record.worstRoom?.name { s += ", \(name)" }
        s += ", at \(pointTime(p))"
        if p.isForecast {
            s += ", a forecast hour"
        } else if p.isHourly {
            s += ", hourly check"
        }
        s += "."
        if showsNumber {
            if let level = p.level { s += " \(level.label)." }
        } else {
            s += " " + historyHiddenSpoken(p)
        }
        if let note = p.capNote { s += " \(note)." }
        if let note = p.sharedWallNote { s += " \(historySentencePart(note))." }
        return s
    }

    // MARK: - The chart

    /// Checked hours: a soft white line over a soft white fill. Forecast hours: the same line,
    /// dashed and dimmer, over a fainter fill. Every hour with a number gets a dot in its answer's
    /// colour (red High risk, green Lower risk). Warning hours have NO number, so they are never put
    /// on the ppm scale: they are yellow bars in a separate row under it, labelled "Warning", and
    /// the line breaks there. The user's own predictions: larger dots, ringed, in their answer's
    /// colour (a Warning one sits in the Warning row). A dashed "now" line on the Day view.
    private func chart(points: [HistoryPoint], linePoints: [HistoryLinePoint], hourly: [HistoryPoint],
                       taps: [HistoryPoint], peak: HistoryPoint?, now: Date, start: Date, end: Date,
                       ticks: [Date], yStep: Double) -> some View {
        let yTop = yStep * 2
        let yTicks: [Double] = [0, yStep, yTop]
        // A point with no number, or whose ppm isn't a real number, sits in the row under the scale.
        let hasWarningRow = points.contains { !$0.isOnScale }
        let warnRow = HistoryChartRules.warningRow(yTop: yTop)
        let yBottom: Double = hasWarningRow ? warnRow.bottom : 0
        let rowTicks: [Double] = hasWarningRow ? [warnRow.mid] : []
        let numbered = hourly.filter { $0.isOnScale }
        let warningHours = hourly.filter { !$0.isOnScale }
        let checkedFill = LinearGradient(colors: [Color.white.opacity(0.22), Color.white.opacity(0.0)],
                                         startPoint: .top, endPoint: .bottom)
        let forecastFill = LinearGradient(colors: [Color.white.opacity(0.08), Color.white.opacity(0.0)],
                                          startPoint: .top, endPoint: .bottom)
        let solidStroke = StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round)
        let dashedStroke = StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round, dash: [4, 4])
        // Typed up front so the mark chains below stay quick for the type checker.
        let checkedLine: Color = Color.white.opacity(0.7)
        let forecastLine: Color = Color.white.opacity(0.35)
        let showNow = range == .day
        return Chart {
            if showNow {
                RuleMark(x: .value("Now", now))
                    .foregroundStyle(Color.white.opacity(0.25))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
            }
            // The hourly checks with a number: one line, split into "checked" and "forecast" parts
            // (and at long gaps and Warning hours) by `series`, so the parts never join up wrongly.
            ForEach(linePoints) { (lp: HistoryLinePoint) in
                AreaMark(x: .value("Time", lp.date),
                         y: .value("Predicted peak (ppm)", lp.ppm),
                         series: .value("Part", lp.series),
                         stacking: .unstacked)
                    .interpolationMethod(.monotone)
                    .foregroundStyle(lp.isForecast ? forecastFill : checkedFill)
                LineMark(x: .value("Time", lp.date),
                         y: .value("Predicted peak (ppm)", lp.ppm),
                         series: .value("Part", lp.series))
                    .interpolationMethod(.monotone)
                    .foregroundStyle(lp.isForecast ? forecastLine : checkedLine)
                    .lineStyle(lp.isForecast ? dashedStroke : solidStroke)
            }
            // Each hour with a number: a dot in its answer's colour (dimmer for forecast hours).
            ForEach(numbered) { (p: HistoryPoint) in
                PointMark(x: .value("Time", p.date),
                          y: .value("Predicted peak (ppm)", p.ppm))
                    .foregroundStyle(historyChartColor(p.level).opacity(p.isForecast ? 0.6 : 1.0))
                    .symbolSize(range == .day ? 28 : 12)
            }
            // Warning hours: a yellow bar for the hour in the Warning row, never at a ppm value.
            ForEach(warningHours) { (p: HistoryPoint) in
                RectangleMark(xStart: .value("Time", p.date),
                              xEnd: .value("Time", p.date.addingTimeInterval(3600)),
                              yStart: .value("Row", warnRow.low),
                              yEnd: .value("Row", warnRow.high))
                    .foregroundStyle(historyChartColor(p.level).opacity(p.isForecast ? 0.55 : 0.95))
            }
            // The user's own Predict CO taps: larger dots with a dark ring, in their answer's
            // colour; a Warning tap sits in the Warning row. They don't join the hourly line.
            ForEach(taps) { (p: HistoryPoint) in
                let y: Double = HistoryChartRules.plotY(ppm: p.ppm, level: p.scaleLevel, yTop: yTop)
                PointMark(x: .value("Time", p.date),
                          y: .value("Predicted peak (ppm)", y))
                    .foregroundStyle(Theme.background)
                    .symbolSize(120)
                PointMark(x: .value("Time", p.date),
                          y: .value("Predicted peak (ppm)", y))
                    .foregroundStyle(historyChartColor(p.level))
                    .symbolSize(60)
            }
        }
        .chartXScale(domain: start...end)
        .chartYScale(domain: yBottom...yTop)
        .chartLegend(.hidden)
        .chartXAxis {
            AxisMarks(values: ticks) { value in
                AxisValueLabel(anchor: .topLeading) {
                    Text(xLabel(value.as(Date.self)))
                        .font(.system(.caption2, design: .monospaced))
                        .foregroundStyle(Theme.caption)
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: yTicks) { value in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [2, 3]))
                    .foregroundStyle(Color.white.opacity(0.28))
                AxisValueLabel {
                    Text(yLabel(value.as(Double.self)))
                        .font(.system(.caption2, design: .monospaced))
                        .foregroundStyle(Theme.caption)
                }
            }
            // The Warning row's label: a word, never a number.
            AxisMarks(position: .leading, values: rowTicks) { _ in
                AxisValueLabel {
                    Text(RiskLevel.cantTell.label)
                        .font(.system(.caption2, design: .monospaced))
                        .foregroundStyle(Theme.color(for: .cantTell))
                }
            }
        }
        .frame(height: 220)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(chartSummary(points: points, peak: peak)))
    }

    /// The key under the chart. VoiceOver gets the same facts from the chart summary.
    private var legend: some View {
        VStack(alignment: .leading, spacing: 4) {
            MonoCaption("SOLID · CHECKED   DASHED · FORECAST   BIG DOT · YOUR PREDICTIONS")
            // One line when it fits, else one key per line (large text, small phones).
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Theme.Space.md) { legendKeys }
                VStack(alignment: .leading, spacing: 4) { legendKeys }
            }
        }
        .accessibilityHidden(true)
    }

    /// Red dot High risk, green dot Lower risk, yellow bar Warning (no number).
    @ViewBuilder private var legendKeys: some View {
        legendKey(color: Theme.color(for: .higher), text: RiskLevel.higher.label, bar: false)
        legendKey(color: Theme.color(for: .lower), text: RiskLevel.lower.label, bar: false)
        legendKey(color: Theme.color(for: .cantTell), text: "\(RiskLevel.cantTell.label), no number", bar: true)
    }

    private func legendKey(color: Color, text: String, bar: Bool) -> some View {
        HStack(spacing: 4) {
            if bar {
                RoundedRectangle(cornerRadius: 1)
                    .fill(color)
                    .frame(width: 12, height: 6)
            } else {
                Circle()
                    .fill(color)
                    .frame(width: 7, height: 7)
            }
            MonoCaption(text)
        }
    }

    private func xLabel(_ date: Date?) -> String {
        guard let d = date else { return "" }
        switch range {
        case .day: return d.formatted(.dateTime.hour())                         // "6 AM"
        case .week: return d.formatted(.dateTime.weekday(.abbreviated))         // "Wed"
        case .month: return d.formatted(.dateTime.month(.abbreviated).day())    // "Dec 3"
        }
    }

    private func yLabel(_ value: Double?) -> String {
        guard let v = value, v.isFinite else { return "" }
        return "\(Int(v.rounded()))"
    }

    /// "Predicted peak CO over today, checked hourly while Heme is open: 14 hourly checks, 10 forecast hours,
    /// shown dashed, 2 predictions you made. Highest 12 ppm at 3 AM, a forecast hour."
    private func chartSummary(points: [HistoryPoint], peak: HistoryPoint?) -> String {
        guard let peak = peak else {
            return "Predicted peak CO over \(range.spokenSpan): no predictions."
        }
        let checked = points.filter { $0.isHourly && !$0.isForecast }.count
        let forecast = points.filter { $0.isForecast }.count
        let taps = points.count - checked - forecast
        var parts: [String] = []
        if checked > 0 {
            parts.append(checked == 1 ? "1 hourly check" : "\(checked) hourly checks")
        }
        if forecast > 0 {
            parts.append(forecast == 1 ? "1 forecast hour, shown dashed" : "\(forecast) forecast hours, shown dashed")
        }
        if taps > 0 {
            parts.append(taps == 1 ? "1 prediction you made" : "\(taps) predictions you made")
        }
        var s = "Predicted peak CO over \(range.spokenSpan)"
        if checked + forecast > 0 { s += ", checked hourly while Heme is open" }
        s += ": " + parts.joined(separator: ", ")
        // The answers, as the chart colours them. Warning is in its own row, with no number.
        let high = points.filter { $0.level == .higher }.count
        let low = points.filter { $0.level == .lower }.count
        let warn = points.count - high - low
        var levels: [String] = []
        if high > 0 { levels.append("\(high) \(RiskLevel.higher.label)") }
        if warn > 0 { levels.append("\(warn) \(RiskLevel.cantTell.label), shown in a row below the scale with no number") }
        if low > 0 { levels.append("\(low) \(RiskLevel.lower.label)") }
        if !levels.isEmpty { s += ". " + levels.joined(separator: ", ") }
        let capped = points.filter { $0.capNote != nil }.count
        if capped > 0 {
            s += capped == 1
                ? ". 1 forecast hour is shown as Warning because that forecast is older or too far ahead"
                : ". \(capped) forecast hours are shown as Warning because those forecasts are older or too far ahead"
        }
        if points.contains(where: { $0.sharedWallNote != nil }) {
            s += ". " + historySentencePart(GreenGates.sharedWallSpotReason)
        }
        if peak.showsNumber {
            s += ". Highest \(PPMText.withUnit(peak.ppm)) at \(pointTime(peak))"
        } else {
            s += ". Worst answer \(historyHiddenWord(peak)) at \(pointTime(peak)), with no number shown"
        }
        if peak.isForecast { s += ", a forecast hour" }
        return s + "."
    }

    // MARK: - The list

    /// The records to list, newest first, as plain rows between hairlines: the user's own
    /// predictions as full rows, hourly checks as compact rows.
    private func list(points: [HistoryPoint], room: String?) -> some View {
        let rows = Array(points.suffix(50).reversed())
        return VStack(alignment: .leading, spacing: 0) {
            if !rows.isEmpty {
                SectionLabel("Predictions")
                    .padding(.bottom, Theme.Space.sm)
            }
            ForEach(rows) { (p: HistoryPoint) in
                if p.isHourly {
                    hourlyRow(p, room: room)
                } else {
                    row(p, room: room)
                }
            }
            if points.count > rows.count {
                MonoCaption("SHOWING THE NEWEST \(rows.count)")
                    .padding(.top, Theme.Space.sm)
            }
            if rows.contains(where: { !$0.showsNumber }) {
                Text(SafetyRules.hiddenPPMNote)
                    .font(.gsCaption)
                    .foregroundStyle(Theme.dim)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, Theme.Space.sm)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func row(_ p: HistoryPoint, room: String?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.md) {
                Text(timeText(p.date))
                    .font(.gsBody)
                    .foregroundStyle(Theme.text)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: Theme.Space.sm)
                Text(historyPPMText(p))
                    .font(.gsMono)
                    .foregroundStyle(p.level.map { Theme.color(for: $0) } ?? Theme.text)
            }
            riskLine(p.level, detail: "")
            if let note = p.capNote {
                capNoteText(note)
            }
            MonoCaption(rowDetail(p, room: room))
            if p.record.usingDemoHouse || p.record.isPlaceholder {
                HStack(spacing: 6) {
                    if p.record.usingDemoHouse {
                        Tag(text: "DEMO HOUSE")
                    }
                    if p.record.isPlaceholder {
                        Tag(text: "PLACEHOLDER", color: Theme.amber)
                    }
                }
            }
        }
        .padding(.vertical, Theme.Space.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .top) { Hairline() }
        // VoiceOver reads the whole prediction as one sentence.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(rowSentence(p, room: room)))
    }

    /// One hourly check, compact: "2 PM ............ ▲ 14 ppm" over
    /// "HOURLY · WIND 7 MPH FROM SW" (+ a FORECAST tag for hours still to come).
    private func hourlyRow(_ p: HistoryPoint, room: String?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.sm) {
                Text(hourText(p.date))
                    .font(.gsBody)
                    .foregroundStyle(p.isForecast ? Theme.dim : Theme.text)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: Theme.Space.sm)
                if let level = p.level {
                    // A shape as well as a colour, so colour is never the only signal.
                    Image(systemName: Theme.symbol(for: level))
                        .font(.caption2)
                        .foregroundStyle(Theme.color(for: level))
                }
                Text(historyPPMText(p))
                    .font(.gsMono)
                    .foregroundStyle(p.level.map { Theme.color(for: $0) } ?? Theme.text)
            }
            HStack(alignment: .center, spacing: 6) {
                MonoCaption("Hourly · \(historyWind(p.record))")
                if p.isForecast {
                    Tag(text: "FORECAST")
                }
                if p.record.isPlaceholder {
                    Tag(text: "PLACEHOLDER", color: Theme.amber)
                }
            }
            if let note = p.capNote {
                capNoteText(note)
            }
        }
        .padding(.vertical, Theme.Space.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .top) { Hairline() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(hourlySentence(p, room: room)))
    }

    /// "KITCHEN · 24 FT FROM THE HOUSE · WIND 4 MPH FROM SW" (MonoCaption uppercases it). Older
    /// records saved only the opening distance: "24 FT TO NEAREST OPENING" (PredictionRecord.distanceCaption).
    private func rowDetail(_ p: HistoryPoint, room: String?) -> String {
        var parts: [String] = []
        if room == nil, let worst = p.record.worstRoom { parts.append(worst.name) }
        parts.append(p.record.distanceCaption)
        parts.append(historyGeneratorLabel(p.record))
        parts.append(historyWind(p.record))
        return parts.joined(separator: " · ")
    }

    private func rowSentence(_ p: HistoryPoint, room: String?) -> String {
        var parts: [String] = [timeText(p.date)]
        var peakPart = historyPeakPart(p)
        if let name = room ?? p.record.worstRoom?.name { peakPart += ", \(name)" }
        parts.append(peakPart)
        if let level = p.level { parts.append(level.label) }
        if let note = p.capNote { parts.append(note) }
        if let note = p.sharedWallNote { parts.append(historySentencePart(note)) }
        parts.append(p.record.distanceSentence)
        parts.append("Generator: " + historyGeneratorLabel(p.record))
        parts.append(historyWind(p.record))
        if p.record.usingDemoHouse { parts.append("Demo house") }
        if p.record.isPlaceholder { parts.append("Placeholder model") }
        return parts.joined(separator: ". ")
    }

    /// "2 PM. Hourly check. Predicted peak 14 parts per million, Kitchen. High risk.
    /// wind 7 mph from SW. NWS observation KAUS."
    private func hourlySentence(_ p: HistoryPoint, room: String?) -> String {
        var parts: [String] = [hourText(p.date)]
        parts.append(p.isForecast ? "Forecast hour, not happened yet" : "Hourly check")
        var peakPart = historyPeakPart(p)
        if let name = room ?? p.record.worstRoom?.name { peakPart += ", \(name)" }
        parts.append(peakPart)
        if let level = p.level { parts.append(level.label) }
        if let note = p.capNote { parts.append(note) }
        if let note = p.sharedWallNote { parts.append(historySentencePart(note)) }
        parts.append(historyWind(p.record))
        if let basis = p.record.weatherBasis, !basis.isEmpty { parts.append(basis) }
        if p.record.usingDemoHouse { parts.append("Demo house") }
        if p.record.isPlaceholder { parts.append("Placeholder model") }
        return parts.joined(separator: ". ")
    }

    /// "9:41 PM" for Day, "Wed 9:41 PM" for Week, "Dec 3, 9:41 PM" for Month.
    private func timeText(_ d: Date) -> String {
        switch range {
        case .day: return d.formatted(date: .omitted, time: .shortened)
        case .week: return d.formatted(.dateTime.weekday(.abbreviated).hour().minute())
        case .month: return d.formatted(.dateTime.month(.abbreviated).day().hour().minute())
        }
    }

    /// An hourly check's clock hour: "3 PM" for Day, "Wed 3 PM" for Week, "Dec 3, 3 PM" for Month.
    private func hourText(_ d: Date) -> String {
        switch range {
        case .day: return d.formatted(.dateTime.hour())
        case .week: return d.formatted(.dateTime.weekday(.abbreviated).hour())
        case .month: return d.formatted(.dateTime.month(.abbreviated).day().hour())
        }
    }

    /// The hour for an hourly check, the minute for one of the user's own predictions.
    private func pointTime(_ p: HistoryPoint) -> String {
        p.isHourly ? hourText(p.date) : timeText(p.date)
    }

    /// "Older forecast: shown as Warning", small and dim, under a forecast hour the cap changed.
    private func capNoteText(_ note: String) -> some View {
        Text(note)
            .font(.gsCaption)
            .foregroundStyle(Theme.dim)
            .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: - Keep screen on

    /// "Keep screen on while watching": hourly checks only run while Heme is open, so this keeps
    /// the phone from locking while Heme is in front (GenSpotApp turns it off in the background).
    private var keepScreenOnToggle: some View {
        VStack(alignment: .leading, spacing: 4) {
            Toggle(isOn: $keepScreenOn) {
                Text("Keep screen on while watching")
                    .font(.gsBody)
                    .foregroundStyle(Theme.text)
            }
            .tint(Theme.ember)
            .accessibilityHint(Text(KeepScreenOn.caption))
            // GenSpotApp applies it too (and turns it off in the background); applied here as
            // well so the switch takes effect at once.
            .onChange(of: keepScreenOn) { _, on in
                KeepScreenOn.apply(enabled: on, phase: scenePhase)
            }
            Text(KeepScreenOn.caption)
                .font(.gsCaption)
                .foregroundStyle(Theme.dim)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityHidden(true)
        }
        .padding(.top, Theme.Space.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .top) { Hairline() }
    }

    // MARK: - Footer

    private var footer: some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            MonoCaption("SAVED ON THIS PHONE ONLY")
            if !history.records.isEmpty {
                QuietLink(title: "Clear history",
                          hint: "Asks first, then deletes every saved prediction") {
                    confirmClear = true
                }
                .padding(.leading, -Theme.Space.md)    // line the text up with the caption
            }
        }
        .padding(.top, Theme.Space.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .top) { Hairline() }
    }
}

// MARK: - Helpers (private to this file)

/// Day = today from midnight, Week = the last 7 days, Month = the last 30 days.
private enum HistoryRange: String, CaseIterable, Identifiable {
    case day = "Day"
    case week = "Week"
    case month = "Month"

    var id: String { rawValue }

    var heading: String {
        switch self {
        case .day: return "Today"
        case .week: return "This week"
        case .month: return "This month"
        }
    }

    /// For VoiceOver ("over today", "from the last 7 days").
    var spokenSpan: String {
        switch self {
        case .day: return "today"
        case .week: return "the last 7 days"
        case .month: return "the last 30 days"
        }
    }

    var emptyLine: String {
        switch self {
        case .day: return "No predictions today"
        case .week: return "No predictions this week"
        case .month: return "No predictions this month"
        }
    }

    /// [start, end): from midnight N days back to the coming midnight.
    func window(now: Date, calendar: Calendar) -> (start: Date, end: Date) {
        let today = calendar.startOfDay(for: now)
        let end = calendar.date(byAdding: .day, value: 1, to: today) ?? today.addingTimeInterval(86_400)
        let daysBack: Int
        switch self {
        case .day: daysBack = 0
        case .week: daysBack = 6
        case .month: daysBack = 29
        }
        let start = calendar.date(byAdding: .day, value: -daysBack, to: today)
            ?? today.addingTimeInterval(-86_400 * Double(daysBack))
        return (start: start, end: end)
    }

    /// Where the x labels go: 12 AM / 6 AM / 12 PM / 6 PM, each weekday, or every 10 days.
    func ticks(start: Date, calendar: Calendar) -> [Date] {
        switch self {
        case .day:
            return [0, 6, 12, 18].compactMap { (h: Int) -> Date? in
                calendar.date(bySettingHour: h, minute: 0, second: 0, of: start)
            }
        case .week:
            return [0, 1, 2, 3, 4, 5, 6].compactMap { (d: Int) -> Date? in
                calendar.date(byAdding: .day, value: d, to: start)
            }
        case .month:
            return [0, 10, 20].compactMap { (d: Int) -> Date? in
                calendar.date(byAdding: .day, value: d, to: start)
            }
        }
    }
}

/// One record on the chart: its record, the ppm for the chosen room, and that room's answer.
private struct HistoryPoint: Identifiable {
    let record: PredictionRecord
    let ppm: Double
    let level: RiskLevel?
    /// The whole answer for this record (same `now`). A room's number follows Results' rule
    /// (SafetyRules.showsRoomPPM): hidden when the room OR the whole answer is Warning.
    var overall: RiskLevel? = nil
    /// "Older forecast: shown as Warning" when the forecast freshness cap changed the level; else nil.
    var capNote: String? = nil
    /// GreenGates.sharedWallSpotReason when the shared-wall cap turned Lower risk into Warning
    /// (the spot is now past a wall shared with a neighbor); else nil.
    var sharedWallNote: String? = nil
    var id: UUID { record.id }
    /// False on Warning (and with no saved answer): no ppm number, and not placed on the ppm scale.
    var showsNumber: Bool {
        guard let level = level, let overall = overall else { return false }
        return SafetyRules.showsRoomPPM(room: level, overall: overall)
    }
    /// On the ppm scale: a number shows and the ppm is a real number. A NaN ppm (an older file; the
    /// text says "ppm unknown") is never handed to Charts: it is drawn in the row under the scale.
    var isOnScale: Bool { showsNumber && ppm.isFinite }
    /// The level the chart rules see: nil (off the ppm scale, in the Warning row) when no number
    /// shows or the ppm isn't a real number.
    var scaleLevel: RiskLevel? { isOnScale ? level : nil }
    var date: Date { record.date }
    /// An hourly check (not one of the user's own Predict CO taps).
    var isHourly: Bool { record.isHourly }
    /// An hourly check for an hour that hadn't happened yet (wind from the forecast).
    var isForecast: Bool { record.isHourly && record.isForecastHour }
}

/// One point of the hourly line. `series` keeps the solid (checked) part, the dashed
/// (forecast) part and the pieces either side of a long gap apart, so Charts never joins them.
private struct HistoryLinePoint: Identifiable {
    let point: HistoryPoint
    let isForecast: Bool
    let segment: Int
    /// The boundary hour appears twice (once in each part), so the id carries the part.
    var id: String { point.id.uuidString + (isForecast ? "-forecast" : "-checked") }
    var series: String { (isForecast ? "forecast " : "checked ") + String(segment) }
    var date: Date { point.date }
    var ppm: Double { point.ppm }
}

/// Hours further apart than this are not joined by the line (the phone was off for a while).
private let historyHourlyGap: TimeInterval = 3 * 3600

/// Shown before the first Predict CO, when there is no spot to check yet.
private let historyHourlyHint = "Tap Predict CO once and Heme will check that spot hourly while it is open."

/// The hourly points (oldest first) as line points. Only points with a number are on the line: a
/// Warning hour (no number) breaks it, so the line never runs through a Warning hour at a made-up
/// ppm (HistoryChartRules.lineSegments). Everything up to the last checked hour is the solid part,
/// everything after it the dashed forecast part; the last checked hour is put in both parts so the
/// two meet. A gap longer than `historyHourlyGap` starts a new segment.
private func historyLinePoints(_ hourly: [HistoryPoint]) -> [HistoryLinePoint] {
    guard !hourly.isEmpty else { return [] }
    let lastChecked: Int? = hourly.lastIndex(where: { (p: HistoryPoint) -> Bool in !p.isForecast })
    let segments: [Int?] = HistoryChartRules.lineSegments(dates: hourly.map { $0.date },
                                                          onScale: hourly.map { $0.isOnScale },
                                                          maxGap: historyHourlyGap)
    var out: [HistoryLinePoint] = []
    for i in hourly.indices {
        guard i < segments.count, let segment = segments[i] else { continue }   // Warning: off the line
        let p = hourly[i]
        let inForecastPart: Bool
        if let lc = lastChecked {
            inForecastPart = i > lc
        } else {
            inForecastPart = true
        }
        out.append(HistoryLinePoint(point: p, isForecast: inForecastPart, segment: segment))
        // The last checked hour joins the forecast part too, when the next hour is on the same piece.
        if let lc = lastChecked, i == lc, i + 1 < segments.count, segments[i + 1] == segment {
            out.append(HistoryLinePoint(point: p, isForecast: true, segment: segment))
        }
    }
    return out
}

/// The History chart's pure rules (tested in HistoryForecastTests). Warning has no ppm number, so
/// it is never placed on the ppm scale: it sits in its own row under 0, labelled "Warning".
enum HistoryChartRules {
    /// Whether a point with this answer goes on the ppm scale: High risk and Lower risk yes;
    /// Warning (and no saved answer) no (SafetyRules.showsPPM).
    static func isOnPPMScale(_ level: RiskLevel?) -> Bool {
        SafetyRules.showsPPM(level)
    }

    /// The highest ppm the scale must cover: points on the scale only.
    static func scaleTop(ppms: [Double], levels: [RiskLevel?]) -> Double {
        var top = 0.0
        for (ppm, level) in zip(ppms, levels) where isOnPPMScale(level) && ppm.isFinite {
            top = max(top, ppm)
        }
        return top
    }

    /// The Warning row, in chart units, all below 0: `bottom` is the chart's lowest value, the bars
    /// run from `low` to `high`, and the row's label and Warning taps sit at `mid`.
    struct WarningRow: Equatable {
        let bottom: Double
        let low: Double
        let mid: Double
        let high: Double
    }

    static func warningRow(yTop: Double) -> WarningRow {
        let h = (yTop.isFinite ? max(yTop, 1) : 1) * 0.2
        return WarningRow(bottom: -h, low: -h * 0.8, mid: -h * 0.525, high: -h * 0.25)
    }

    /// Where a point is drawn: its ppm when it is on the scale, else the Warning row (below 0,
    /// whatever its ppm). A ppm that isn't a real number (NaN or infinite) is off the scale too, so
    /// no NaN ever reaches Charts.
    static func plotY(ppm: Double, level: RiskLevel?, yTop: Double) -> Double {
        guard isOnPPMScale(level), ppm.isFinite else { return warningRow(yTop: yTop).mid }
        return ppm
    }

    /// The line piece each point (oldest first) belongs to, or nil for a point that is not on the
    /// line (not on the scale). A point off the scale, or a gap longer than `maxGap`, starts a new
    /// piece, so the line never joins across a Warning hour.
    static func lineSegments(dates: [Date], onScale: [Bool], maxGap: TimeInterval) -> [Int?] {
        var out: [Int?] = []
        var segment = 0
        for i in dates.indices {
            guard i < onScale.count, onScale[i] else {
                segment += 1
                out.append(nil)
                continue
            }
            if i > 0, dates[i].timeIntervalSince(dates[i - 1]) > maxGap {
                segment += 1
            }
            out.append(segment)
        }
        return out
    }
}

/// What the list shows (oldest first; the list reverses it): every prediction the user made,
/// every hourly check up to now, and only the next 6 forecast hours. The chart shows them all.
private func historyListPoints(_ points: [HistoryPoint], now: Date) -> [HistoryPoint] {
    var upcoming = 0
    var out: [HistoryPoint] = []
    for p in points {
        if p.isHourly && p.date > now {
            if upcoming >= 6 { continue }
            upcoming += 1
        }
        out.append(p)
    }
    return out
}

/// "2:00 PM" today, "Dec 15, 2:00 PM" on another day.
private func historyCheckTime(_ d: Date) -> String {
    if Calendar.current.isDateInToday(d) {
        return d.formatted(date: .omitted, time: .shortened)
    }
    return d.formatted(.dateTime.month(.abbreviated).day().hour().minute())
}

/// The saved generator type and size as short text (PredictionRecord.generatorLabel: an older
/// CO-reducing record may have been a PGMA G300 generator, so it says both; an unknown stored value
/// is shown as saved). Records saved before sizes existed say "size: Not sure". The generator's
/// name or catalog model comes first when the record has one ("Honda EU2200i · Conventional, ...").
private func historyGeneratorLabel(_ record: PredictionRecord) -> String {
    let base = "\(record.generatorLabel), size: \(GeneratorSize.stored(record.generatorSize).shortLabel)"
    if let name = GeneratorSetup.cleanName(record.generatorModel) { return "\(name) · \(base)" }
    return base
}

/// A chart mark's colour: the app's risk colour for its answer (red / yellow / green), or faint
/// white for a record with no saved answer.
private func historyChartColor(_ level: RiskLevel?) -> Color {
    level.map { Theme.color(for: $0) } ?? Theme.faint
}

/// The answer as a short word. Never "safe".
private func historyRiskWord(_ level: RiskLevel) -> String {
    level.label
}

/// How bad an answer is, for picking the summary's point: High risk 2, Warning (or no saved
/// answer) 1, Lower risk 0.
private func historySeverity(_ level: RiskLevel?) -> Int {
    switch level {
    case .some(.higher): return 2
    case .some(.lower): return 0
    default: return 1
    }
}

/// The order for the summary's big number: the worst answer wins, then the highest ppm. So a
/// High risk hour is never hidden behind a Warning hour, and a Warning hour never behind a
/// Lower risk one.
private func historyPeakBefore(_ a: HistoryPoint, _ b: HistoryPoint) -> Bool {
    let sa = historySeverity(a.level)
    let sb = historySeverity(b.level)
    if sa != sb { return sa < sb }
    // An unknown (NaN) ppm counts as the highest: it could be anything, and NaN would break the order.
    let pa = a.ppm.isNaN ? Double.infinity : a.ppm
    let pb = b.ppm.isNaN ? Double.infinity : b.ppm
    return pa < pb
}

/// The word shown in place of a hidden number: "Warning", or a dash for a record with no saved
/// answer for this room.
private func historyHiddenWord(_ p: HistoryPoint) -> String {
    p.level == nil ? "—" : SafetyRules.hiddenPPMWord
}

/// "14 ppm", or on Warning the word instead (SafetyRules.showsPPM).
private func historyPPMText(_ p: HistoryPoint) -> String {
    p.showsNumber ? PPMText.withUnit(p.ppm) : historyHiddenWord(p)
}

/// A note as one part of a sentence joined with ". ": its own last full stop taken off.
private func historySentencePart(_ note: String) -> String {
    note.hasSuffix(".") ? String(note.dropLast()) : note
}

/// For VoiceOver: why there is no number.
private func historyHiddenSpoken(_ p: HistoryPoint) -> String {
    p.level == nil ? "No answer saved for this room, so no number is shown." : SafetyRules.hiddenPPMSpoken
}

/// For VoiceOver: "Predicted peak 14 parts per million", or that no number is shown on Warning.
private func historyPeakPart(_ p: HistoryPoint) -> String {
    p.showsNumber
        ? "Predicted peak \(PPMText.spoken(p.ppm))"
        : "No number shown: the estimate could be far too low here"
}

/// The y grid step: the smallest nice number (1, 2, 5, 10, 20, 25, 50 ...) whose double covers
/// the data, so the axis is 0, step, 2 x step and never shorter than 0 ... 2.
private func historyYStep(_ top: Double) -> Double {
    let m = top.isFinite ? max(top, 0) : 0
    if m <= 2 { return 1 }
    var magnitude = 1.0
    while magnitude < 10_000_000 {
        for k in [1.0, 2.0, 2.5, 5.0] {
            let s = k * magnitude
            if s != s.rounded() { continue }      // keep whole numbers (no 2.5)
            if s * 2 >= m { return s }
        }
        magnitude *= 10
    }
    return magnitude
}

/// "wind 4 mph from SW", or "wind 4 mph, no direction" for an hour that had wind but no
/// direction (PredictionRecord.windText: its saved direction is only a stand-in).
private func historyWind(_ r: PredictionRecord) -> String {
    r.windText
}
