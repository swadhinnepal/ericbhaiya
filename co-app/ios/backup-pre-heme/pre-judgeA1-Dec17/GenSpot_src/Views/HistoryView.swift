import SwiftUI
import Charts

/// The History tab: the watched generator spot checked every hour, plus every prediction the
/// user asked for (by tapping "Predict CO"), over a day, a week or a month. Heme v2 look, laid
/// out like eric's "test score history" screenshot: a title, a room picker capsule, a
/// Day / Week / Month control, the highest predicted peak as one big number, a glowing line
/// chart (solid for checked hours, dashed for forecast hours, bright dots for the user's own
/// predictions), then the predictions as plain rows.
///
/// Heme has NO CO sensor. Every point here is a PREDICTION, never a reading, and nothing here
/// ever says "safe". The data lives in PredictionHistory (saved on this phone only).
struct HistoryView: View {
    @EnvironmentObject var state: AppState
    @ObservedObject var history: PredictionHistory

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The room the chart shows. "" = All rooms (the worst room in each prediction).
    @AppStorage("heme.history.room") private var roomChoice: String = ""
    @State private var range: HistoryRange = .day
    @State private var confirmClear = false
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
        let points = historyPoints(from: window.start, to: window.end, room: room)
        // The worst answer first (High risk, then Warning, then Lower risk), then the highest ppm.
        let peak = points.max(by: historyPeakBefore)
        let yStep = historyYStep(points.map(\.ppm).max() ?? 0)
        let hourly = points.filter { $0.isHourly }
        let taps = points.filter { !$0.isHourly }
        let linePoints = historyLinePoints(hourly)
        let lonePoints = historyLonePoints(hourly)
        let listed = historyListPoints(points, now: now)

        return ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.lg) {
                ScreenTitle(title: "History", caption: "PREDICTIONS · NOT SENSOR READINGS")

                AlarmReminder()

                roomPicker(names: names, room: room)

                rangePicker

                summary(peak: peak, room: room)
                    .padding(.top, Theme.Space.xs)

                VStack(alignment: .leading, spacing: Theme.Space.sm) {
                    chart(points: points, linePoints: linePoints, lonePoints: lonePoints, taps: taps,
                          peak: peak, now: now, start: window.start, end: window.end,
                          ticks: ticks, yStep: yStep)
                    if !points.isEmpty {
                        legend
                    }
                }

                list(points: listed, room: room)

                footer
            }
            .padding(.horizontal, Theme.Space.xl)
            .padding(.vertical, Theme.Space.xl)
        }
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
    /// oldest first. Records that don't have the chosen room are skipped.
    private func historyPoints(from start: Date, to end: Date, room: String?) -> [HistoryPoint] {
        history.predictions(from: start, to: end).compactMap { (r: PredictionRecord) -> HistoryPoint? in
            guard let ppm = r.peak(forRoom: room) else { return nil }
            return HistoryPoint(record: r, ppm: SafetyRules.displayPPM(ppm), level: r.level(forRoom: room))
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
                let showsNumber = SafetyRules.showsPPM(peak.level)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    // Warning: the level word, never a number (SafetyRules.showsPPM).
                    Text(showsNumber ? "\(Int(peak.ppm))" : historyHiddenWord(peak.level))
                        .font(.gsHero)
                        .foregroundStyle(Theme.text)
                        .shadow(color: Color.white.opacity(0.28), radius: 10)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    if showsNumber {
                        Text("ppm")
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
            } else {
                Text("—")
                    .font(.gsHero)
                    .foregroundStyle(Theme.faint)
                    .accessibilityHidden(true)
                Text(history.records.isEmpty ? "No predictions yet" : range.emptyLine)
                    .font(.gsHeadline)
                    .foregroundStyle(Theme.text)
                    .fixedSize(horizontal: false, vertical: true)
                Text(state.hasWatchedSpot ? "Tap Predict CO on the Scan tab to add one." : historyHourlyHint)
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
                HStack(alignment: .center, spacing: Theme.Space.sm) {
                    MonoCaption(state.isCheckingHourly ? "Checking the wind…" : hourlyCheckedLine)
                        .accessibilityLabel(Text(state.isCheckingHourly
                                                 ? "Checking the wind for the watched spot now."
                                                 : hourlyCheckedSentence))
                    Spacer(minLength: 0)
                    QuietLink(title: "Check now",
                              color: state.isCheckingHourly ? Theme.faint : Theme.ice,
                              hint: "Checks this hour's wind for the generator spot you last predicted, and updates History") {
                        Haptics.tap()
                        state.runHourlyCheck(force: true)
                    }
                    .disabled(state.isCheckingHourly)
                    .padding(.trailing, -Theme.Space.md)   // line the text up with the right edge
                }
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

    /// "Checked every hour · Last check 2:00 PM" (MonoCaption uppercases it).
    private var hourlyCheckedLine: String {
        guard let last = state.lastHourlyCheck else { return "Checked every hour" }
        return "Checked every hour · Last check \(historyCheckTime(last))"
    }

    private var hourlyCheckedSentence: String {
        guard let last = state.lastHourlyCheck else { return "Checked every hour." }
        return "Checked every hour. Last check at \(historyCheckTime(last))."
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
        let showsNumber = SafetyRules.showsPPM(p.level)
        var s = showsNumber
            ? "Highest predicted peak \(range.spokenSpan): \(Int(p.ppm)) parts per million"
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
            s += " " + historyHiddenSpoken(p.level)
        }
        return s
    }

    // MARK: - The chart

    /// Checked hours: a glowing white line over a soft white fill. Forecast hours: the same line,
    /// dashed and dimmer, over a fainter fill. The user's own predictions: bright dots on top.
    /// A dashed "now" line on the Day view, dotted grid lines, small grey labels.
    private func chart(points: [HistoryPoint], linePoints: [HistoryLinePoint], lonePoints: [HistoryPoint],
                       taps: [HistoryPoint], peak: HistoryPoint?, now: Date, start: Date, end: Date,
                       ticks: [Date], yStep: Double) -> some View {
        let yTop = yStep * 2
        let yTicks: [Double] = [0, yStep, yTop]
        let checkedFill = LinearGradient(colors: [Color.white.opacity(0.35), Color.white.opacity(0.0)],
                                         startPoint: .top, endPoint: .bottom)
        let forecastFill = LinearGradient(colors: [Color.white.opacity(0.12), Color.white.opacity(0.0)],
                                          startPoint: .top, endPoint: .bottom)
        let solidStroke = StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round)
        let dashedStroke = StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round, dash: [4, 4])
        // Typed up front so the LineMark chain below stays quick for the type checker.
        let checkedLine: Color = Color.white
        let forecastLine: Color = Color.white.opacity(0.45)
        let checkedGlow: Color = Color.white.opacity(0.7)
        let forecastGlow: Color = Color.white.opacity(0.0)
        let showNow = range == .day
        return Chart {
            if showNow {
                RuleMark(x: .value("Now", now))
                    .foregroundStyle(Color.white.opacity(0.25))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
            }
            // The hourly checks: one line, split into "checked" and "forecast" parts (and at
            // long gaps) by `series`, so the parts never join up wrongly.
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
                    .shadow(color: lp.isForecast ? forecastGlow : checkedGlow, radius: 6)
            }
            // An hour with no hour next to it has no line, so it gets a small dot.
            ForEach(lonePoints) { (p: HistoryPoint) in
                PointMark(x: .value("Time", p.date),
                          y: .value("Predicted peak (ppm)", p.ppm))
                    .foregroundStyle(Color.white.opacity(p.isForecast ? 0.45 : 0.85))
                    .symbolSize(20)
            }
            // The user's own Predict CO taps: bright dots on top, with a dark ring so they stand
            // off the line. They don't join the hourly line.
            ForEach(taps) { (p: HistoryPoint) in
                PointMark(x: .value("Time", p.date),
                          y: .value("Predicted peak (ppm)", p.ppm))
                    .foregroundStyle(Theme.background)
                    .symbolSize(120)
                PointMark(x: .value("Time", p.date),
                          y: .value("Predicted peak (ppm)", p.ppm))
                    .foregroundStyle(Color.white)
                    .symbolSize(60)
                    .shadow(color: Color.white.opacity(0.8), radius: 5)
            }
        }
        .chartXScale(domain: start...end)
        .chartYScale(domain: 0...yTop)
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
        }
        .frame(height: 220)
        .accessibilityLabel(Text(chartSummary(points: points, peak: peak)))
    }

    /// The key under the chart. VoiceOver gets the same facts from the chart summary.
    private var legend: some View {
        MonoCaption("SOLID · CHECKED   DASHED · FORECAST   ● YOUR PREDICTIONS")
            .accessibilityHidden(true)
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

    /// "Predicted peak CO over today, checked every hour: 14 hourly checks, 10 forecast hours,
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
        if checked + forecast > 0 { s += ", checked every hour" }
        s += ": " + parts.joined(separator: ", ")
        if SafetyRules.showsPPM(peak.level) {
            s += ". Highest \(Int(peak.ppm)) ppm at \(pointTime(peak))"
        } else {
            s += ". Worst answer \(historyHiddenWord(peak.level)) at \(pointTime(peak)), with no number shown"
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
            if rows.contains(where: { !SafetyRules.showsPPM($0.level) }) {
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
    /// "HOURLY · WIND 3.1 M/S FROM SW" (+ a FORECAST tag for hours still to come).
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
        }
        .padding(.vertical, Theme.Space.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .top) { Hairline() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(hourlySentence(p, room: room)))
    }

    /// "KITCHEN · 24 FT TO NEAREST OPENING · WIND 2.0 M/S FROM SW" (MonoCaption uppercases it).
    private func rowDetail(_ p: HistoryPoint, room: String?) -> String {
        var parts: [String] = []
        if room == nil, let worst = p.record.worstRoom { parts.append(worst.name) }
        parts.append("\(historyFeet(p.record.nearestOpeningMeters)) ft to nearest opening")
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
        parts.append("Generator \(historyFeet(p.record.nearestOpeningMeters)) feet from the nearest opening")
        parts.append("Generator: " + historyGeneratorLabel(p.record))
        parts.append(historyWind(p.record))
        if p.record.usingDemoHouse { parts.append("Demo house") }
        if p.record.isPlaceholder { parts.append("Placeholder model") }
        return parts.joined(separator: ". ")
    }

    /// "2 PM. Hourly check. Predicted peak 14 parts per million, Kitchen. High risk.
    /// wind 3.1 m/s from SW. NWS observation KAUS."
    private func hourlySentence(_ p: HistoryPoint, room: String?) -> String {
        var parts: [String] = [hourText(p.date)]
        parts.append(p.isForecast ? "Forecast hour, not happened yet" : "Hourly check")
        var peakPart = historyPeakPart(p)
        if let name = room ?? p.record.worstRoom?.name { peakPart += ", \(name)" }
        parts.append(peakPart)
        if let level = p.level { parts.append(level.label) }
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
    var id: UUID { record.id }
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
private let historyHourlyHint = "Tap Predict CO once and Heme will check that spot every hour."

/// The hourly points (oldest first) as line points. Everything up to the last checked hour is
/// the solid part, everything after it the dashed forecast part; the last checked hour is put
/// in both parts so the two meet. A gap longer than `historyHourlyGap` starts a new segment.
private func historyLinePoints(_ hourly: [HistoryPoint]) -> [HistoryLinePoint] {
    guard !hourly.isEmpty else { return [] }
    let lastChecked: Int? = hourly.lastIndex(where: { (p: HistoryPoint) -> Bool in !p.isForecast })
    var out: [HistoryLinePoint] = []
    var segment = 0
    for i in hourly.indices {
        let p = hourly[i]
        if i > 0, p.date.timeIntervalSince(hourly[i - 1].date) > historyHourlyGap {
            segment += 1
        }
        let inForecastPart: Bool
        if let lc = lastChecked {
            inForecastPart = i > lc
        } else {
            inForecastPart = true
        }
        out.append(HistoryLinePoint(point: p, isForecast: inForecastPart, segment: segment))
        if let lc = lastChecked, i == lc, i + 1 < hourly.count,
           hourly[i + 1].date.timeIntervalSince(p.date) <= historyHourlyGap {
            out.append(HistoryLinePoint(point: p, isForecast: true, segment: segment))
        }
    }
    return out
}

/// Hourly points with no other hour close enough to draw a line to: they get a small dot.
private func historyLonePoints(_ hourly: [HistoryPoint]) -> [HistoryPoint] {
    hourly.indices.compactMap { (i: Int) -> HistoryPoint? in
        let p = hourly[i]
        let nearBefore = i > 0 && p.date.timeIntervalSince(hourly[i - 1].date) <= historyHourlyGap
        let nearAfter = i + 1 < hourly.count && hourly[i + 1].date.timeIntervalSince(p.date) <= historyHourlyGap
        return (nearBefore || nearAfter) ? nil : p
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
    return a.ppm < b.ppm
}

/// The word shown in place of a hidden number: "Warning", or a dash for a record with no saved
/// answer for this room.
private func historyHiddenWord(_ level: RiskLevel?) -> String {
    level.map { $0.label } ?? "—"
}

/// "14 ppm", or on Warning the word instead (SafetyRules.showsPPM).
private func historyPPMText(_ p: HistoryPoint) -> String {
    SafetyRules.showsPPM(p.level) ? "\(Int(p.ppm)) ppm" : historyHiddenWord(p.level)
}

/// For VoiceOver: why there is no number.
private func historyHiddenSpoken(_ level: RiskLevel?) -> String {
    level == nil ? "No answer saved for this room, so no number is shown." : SafetyRules.hiddenPPMSpoken
}

/// For VoiceOver: "Predicted peak 14 parts per million", or that no number is shown on Warning.
private func historyPeakPart(_ p: HistoryPoint) -> String {
    SafetyRules.showsPPM(p.level)
        ? "Predicted peak \(Int(p.ppm)) parts per million"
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

/// Metres to whole feet, as text. A number that isn't real shows as a dash.
private func historyFeet(_ meters: Double) -> String {
    guard meters.isFinite, meters >= 0 else { return "—" }
    let feet = min(meters * 3.28084, 99_999)
    return "\(Int(feet.rounded()))"
}

/// "wind 2.0 m/s from SW".
private func historyWind(_ r: PredictionRecord) -> String {
    let w = Weather(windSpeed: r.windSpeed, windFromDegrees: r.windFromDegrees, outdoorTempC: r.outdoorTempC)
    let speed = r.windSpeed.isFinite ? String(format: "%.1f", r.windSpeed) : "—"
    return "wind \(speed) m/s from \(w.windFromCompass)"
}
