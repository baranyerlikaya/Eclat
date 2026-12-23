import KodaCore
import SwiftUI
import Translation
import os

/// Synced lyrics that follow the song. Word-timed lines fill word by word as
/// they are sung: each word lights up from its left edge, rises a touch as it
/// starts, and a long held note swells and glows. Line-timed lines light as a
/// whole. Gaps of four seconds or more show three dots that fill until the next line.
///
/// Only the line being sung redraws every frame; the list around it updates a
/// few times a second, when the line changes.
struct SyncedLyrics: View {
    let lines: [LyricLine]
    @Environment(AppModel.self) private var app
    @Environment(Player.self) private var player
    @Environment(Library.self) private var library
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @State private var userScrolled = false
    @State private var moving = false
    @State private var viewport: CGSize = .zero

    private var followsAutomatically: Bool {
        userScrolled && !moving && !voiceOver && player.wantsToPlay && shareFrom == nil
    }

    private var followAnimation: Animation? {
        reduceMotion || !app.settings.lyricsMotion ? nil : .spring(response: 0.48, dampingFraction: 0.86)
    }

    private func follow(_ proxy: ScrollViewProxy, line: Int?, animated: Bool = true) {
        guard !userScrolled, let target = line ?? lines.first?.id else { return }
        withAnimation(animated ? followAnimation : nil) {
            proxy.scrollTo(target, anchor: UnitPoint(x: 0.5, y: 0.34))
        }
    }

    /// How far the lines have scrolled up, up to `topFadeHeight`: the top fade grows with it.
    @State private var topFade: CGFloat = 0
    static let topFadeHeight: CGFloat = 56
    @State private var shareFrom: ShareStart?
    /// The lyrics' language, told from all their lines.
    @State private var language: String?
    /// Each line in Latin letters, by line id, for lyrics in another script.
    @State private var pronunciations: [Int: String] = [:]
    /// Each line in the listener's language, by line id, once translated.
    @State private var translations: [Int: String] = [:]
    /// Set while translation is wanted and possible: the system translates on the device,
    /// asking first to download the languages if they aren't yet.
    @State private var translating: TranslationSession.Configuration?

    private struct ShareStart: Identifiable {
        let line: Int
        let song: Song
        var id: Int { line }
    }

    /// The listener's correction for this song; positive shows each line later.
    private var offset: TimeInterval { player.current.map { library.lyricsOffset(for: $0.id) } ?? 0 }
    private var hasDuet: Bool { lines.contains { $0.voice != .lead } }

    /// Whether Translation can take these lyrics into the listener's language; nil until asked.
    @State private var translatable: Bool?

    /// The listener's own language: the device's first, not `Locale.current`, which follows the
    /// languages Koda is localized into (English only), so a Korean listener read as English.
    static var listenerLanguage: Locale.Language {
        Locale.preferredLanguages.first.map(Locale.Language.init(identifier:)) ?? Locale.current.language
    }

    /// Lyrics in a language other than the listener's, in a pair Translation supports.
    private var canTranslate: Bool {
        guard let language, let code = Locale.Language(identifier: language).languageCode else { return false }
        return code != Self.listenerLanguage.languageCode && translatable == true
    }

    /// The line under a line, as chosen and available.
    private func extra(for line: LyricLine) -> String? {
        switch app.settings.lyricsExtra {
        case .off: nil
        case .translation: canTranslate ? translations[line.id] : nil
        case .pronunciation: pronunciations[line.id]
        }
    }

    /// What can go under the lines of these lyrics; Off always.
    private var extraChoices: [AppSettings.LyricsExtra] {
        AppSettings.LyricsExtra.allCases.filter { choice in
            switch choice {
            case .off: true
            case .translation: canTranslate
            case .pronunciation: !pronunciations.isEmpty
            }
        }
    }

    /// Compensate for the 100 ms row polling interval only.
    private static let lead: TimeInterval = 0.05
    /// How far past the panel's sides the lyrics may draw: Now Playing's own side margin.
    static let bleed: CGFloat = 24

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.1)) { context in
            let time = player.position(at: context.date) + Self.lead - offset
            let current = Lyrics.index(of: time, in: lines)
            let activeID = current.map { lines[$0].id }
            let interlude = Interlude(lines: lines, current: current, time: time)
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: viewport.height < 300 ? 16 : 24) {
                        if let interlude, interlude.after == nil {
                            InterludeDots(interlude: interlude, playing: player.wantsToPlay && app.settings.lyricsMotion).id("interlude")
                        }
                        ForEach(lines) { line in
                            let isCurrent = line.id == activeID && interlude == nil
                            LyricRow(line: line, isCurrent: isCurrent, distance: activeID.map { abs(line.id - $0) } ?? line.id + 1,
                                     hasDuet: hasDuet, offset: offset, style: LyricsStyle(app.settings), player: player,
                                     extra: extra(for: line), browsing: userScrolled || voiceOver || activeID == nil)
                                .id(line.id)
                                .contentShape(.rect)
                                .onTapGesture {
                                    player.seek(to: max(0, line.time + offset))
                                    userScrolled = false
                                }
                                .contextMenu {
                                    if let song = player.current, !line.text.isEmpty {
                                        Button("Share Lyrics…", systemImage: "square.and.arrow.up") {
                                            shareFrom = ShareStart(line: line.id, song: song)
                                        }
                                        Button("Play from Here", systemImage: "play") {
                                            player.seek(to: max(0, line.time + offset))
                                            userScrolled = false
                                        }
                                    }
                                }
                            if let interlude, interlude.after == line.id {
                                InterludeDots(interlude: interlude, playing: player.wantsToPlay && app.settings.lyricsMotion).id("interlude")
                            }
                        }
                    }
                    // The first line starts right under the song; the room below lets the
                    // last lines still reach the reading position a third of the way down.
                    .padding(.top, 12)
                    .padding(.bottom, max(110, viewport.height * 0.7))
                    .padding(.horizontal, SyncedLyrics.bleed)
                    .animation(followAnimation, value: current)
                    .animation(followAnimation, value: interlude != nil)
                }
                .scrollIndicators(.hidden)
                .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { _, scrolled in
                    topFade = min(max(scrolled, 0), Self.topFadeHeight)
                }
                .onScrollPhaseChange { _, phase in
                    // Programmatic animation never counts as a manual scroll.
                    moving = phase != .idle
                    if phase == .interacting { userScrolled = true }
                }
                .onGeometryChange(for: CGSize.self) { $0.size } action: { newSize in
                    viewport = newSize
                    follow(proxy, line: activeID, animated: false)
                }
                .onChange(of: activeID, initial: true) { previous, next in
                    follow(proxy, line: next, animated: previous != next)
                }
                .onChange(of: userScrolled) { _, manual in
                    if !manual { follow(proxy, line: activeID) }
                }
                .onChange(of: app.settings.lyricsExtra) { follow(proxy, line: activeID) }
            }
        }
        // Lines fade as they pass under the song, but only once there are lines up there: at the
        // top a fixed fade washed out the first line, which rests right under the title.
        .mask {
            VStack(spacing: 0) {
                LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
                    .frame(height: topFade)
                LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.83), .init(color: .clear, location: 1)],
                               startPoint: .top, endPoint: .bottom)
            }
        }
        // The lyrics run out to the screen edges, padded back in line with the rest of the
        // player, so a glowing or swelling word at either edge is not cut off by the scroll view.
        .padding(.horizontal, -Self.bleed)
        .overlay(alignment: .bottomTrailing) {
            if userScrolled {
                Button("Follow", systemImage: "arrow.down.to.line") { userScrolled = false }
                    .font(.scaled(.footnote).weight(.semibold))
                    .buttonStyle(.glass)
                    .padding(.vertical, 8)
                    .padding(.horizontal, Self.bleed + 8)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .overlay(alignment: .bottomLeading) {
            if extraChoices.count > 1 { extraMenu }
        }
        .animation(followAnimation, value: userScrolled)
        .task(id: followsAutomatically) {
            guard followsAutomatically else { return }
            do { try await Task.sleep(for: .seconds(6)) } catch { return }
            userScrolled = false
        }
        .animation(.smooth, value: app.settings.lyricsExtra)
        .task(id: lines) { await readLanguage() }
        .onChange(of: app.settings.lyricsExtra) { updateTranslation() }
        .translationTask(translating, action: Self.translator(lines, into: $translations))
        .sheet(item: $shareFrom) { start in
            LyricsShareSheet(lines: lines, song: start.song, startingAt: start.line)
                .appEnvironment(app)
                .environment(\.colorScheme, .dark)
        }
    }
}

extension SyncedLyrics {
    /// Translation or Pronunciation under each line, as Music offers them for lyrics in
    /// another language or script; shown only when one of them is possible.
    private var extraMenu: some View {
        Menu {
            Picker("Under Each Line", selection: Binding(get: { app.settings.lyricsExtra }, set: { app.settings.lyricsExtra = $0 })) {
                ForEach(extraChoices) { choice in
                    Label(choice.title, systemImage: choice.systemImage).tag(choice)
                }
            }
        } label: {
            Image(systemName: "translate")
                .font(.scaled(.footnote).weight(.semibold))
                .frame(width: 34, height: 34)
        }
        .menuIndicator(.hidden)
        .buttonStyle(MusicPress())
        .padding(.vertical, 8)
        .padding(.horizontal, Self.bleed + 8)
        .accessibilityLabel("Translation and Pronunciation")
    }

    /// The language and the pronunciations are worked out once per lyrics, off the main thread.
    private func readLanguage() async {
        translations = [:]
        translating = nil
        translatable = nil
        let ids = lines.map(\.id)
        let texts = lines.map(\.text)
        let (found, said) = await Task.detached(priority: .userInitiated) { () -> (String?, [Int: String]) in
            let language = LyricsRomanizer.language(of: texts)
            guard LyricsRomanizer.needsRomanization(texts) else { return (language, [:]) }
            var said: [Int: String] = [:]
            for (id, text) in zip(ids, texts) {
                if let latin = LyricsRomanizer.romanize(text, language: language) { said[id] = latin }
            }
            return (language, said)
        }.value
        guard !Task.isCancelled else { return }
        var supported = false
        if let found {
            let status = await LanguageAvailability().status(from: Locale.Language(identifier: found), to: Self.listenerLanguage)
            supported = status != .unsupported
        }
        guard !Task.isCancelled else { return }
        language = found
        translatable = supported
        pronunciations = said
        updateTranslation()
    }

    /// The session is the system's and isn't sendable, so the translating is done outside the
    /// main actor, in a closure made here, and only the results come back to it.
    nonisolated private static func translator(_ lines: [LyricLine], into store: Binding<[Int: String]>) -> @concurrent (TranslationSession) async -> Void {
        { @concurrent session in
            let requests = lines.filter { !$0.text.trimmingCharacters(in: .whitespaces).isEmpty }
                .map { TranslationSession.Request(sourceText: $0.text, clientIdentifier: String($0.id)) }
            var found: [Int: String] = [:]
            do {
                for response in try await session.translations(from: requests) {
                    if let id = response.clientIdentifier.flatMap(Int.init) { found[id] = response.targetText }
                }
            } catch {
                // One line the model can't take fails the whole batch, so go line by line.
                TranslationLog.logger.error("Lyrics batch failed: \(String(describing: error), privacy: .public)")
                for request in requests {
                    guard let response = try? await session.translate(request.sourceText),
                          let id = request.clientIdentifier.flatMap(Int.init) else { continue }
                    found[id] = response.targetText
                }
                if found.isEmpty { TranslationLog.logger.error("No lyrics line translated") }
            }
            let translated = found
            await MainActor.run { withAnimation(.smooth) { store.wrappedValue = translated } }
        }
    }

    private func updateTranslation() {
        guard app.settings.lyricsExtra == .translation, canTranslate, let language else {
            translating = nil
            return
        }
        // Off clears it, so picking Translation again after a failure (a download declined) asks once more.
        if translating == nil, translations.isEmpty {
            translating = TranslationSession.Configuration(source: Locale.Language(identifier: language), target: Self.listenerLanguage)
        }
    }
}

private nonisolated enum TranslationLog {
    static let logger = Logger(subsystem: "Koda", category: "Translation")
}

/// A gap in the singing long enough to show the dots: before the first line, or after `after`.
struct Interlude: Equatable {
    var after: Int?
    var progress: Double

    static let minimumGap: TimeInterval = 4

    init?(lines: [LyricLine], current: Int?, time: TimeInterval) {
        guard let first = lines.first else { return nil }
        guard let current else {
            guard first.time >= Self.minimumGap, time >= 0 else { return nil }
            after = nil
            progress = min(1, max(0, time / first.time))
            return
        }
        let line = lines[current]
        guard current + 1 < lines.count, let end = line.end else { return nil }
        let next = lines[current + 1].time
        guard next - end >= Self.minimumGap, time > end + 0.3 else { return nil }
        after = current
        progress = min(1, max(0, (time - end) / (next - end)))
    }
}

/// Three dots that fill in turn through an instrumental gap, breathing while they wait.
private struct InterludeDots: View {
    let interlude: Interlude
    let playing: Bool
    @Environment(\.playerLowPower) private var lowPower
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase
    @State private var clock = LightClock()

    var body: some View {
        TimelineView(.animation(minimumInterval: lowPower ? 1.0 / 24 : 1.0 / 60, paused: clock.paused)) { tick in
            let ending = max(0, (interlude.progress - 0.92) / 0.08)
            Rectangle().fill(Color.primary)
                .frame(width: 66, height: 20)
                .colorEffect(ShaderLibrary.interludeDrops(
                    .boundingRect, .float(Float(clock.time(at: tick.date))),
                    .float(Float(interlude.progress))))
                .shadow(color: Color.primary.opacity(0.22), radius: 2)
                .scaleEffect(reduceMotion ? 1 : 1 - 0.48 * ending)
                .opacity(1 - ending)
        }
        .onChange(of: playing && !reduceMotion && phase == .active, initial: true) { _, active in
            clock.run(active, at: .now)
        }
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .transition(reduceMotion ? .opacity : .scale(scale: 0.5, anchor: .leading).combined(with: .opacity))
        .accessibilityLabel("Instrumental")
    }
}

/// One line of lyrics, current or resting, on its singer's side.
struct LyricRow: View {
    let line: LyricLine
    let isCurrent: Bool
    let distance: Int
    let hasDuet: Bool
    let offset: TimeInterval
    /// Passed in rather than read from the environment: the Mac draws a row's context-menu
    /// preview outside the window, where the app's environment objects don't reach.
    let style: LyricsStyle
    let player: Player
    /// A translation or pronunciation shown under the line.
    var extra: String? = nil
    var browsing = false
    @Environment(\.playerLowPower) private var lowPower

    private var focused: Bool {
        !browsing && !reduceMotion && style.motion && contrast != .increased && !lowPower
    }

    private var depth: Int { focused ? min(3, distance) : 0 }

    private var inkOpacity: Double {
        if isCurrent { return 1 }
        if browsing || contrast == .increased { return 0.84 }
        if !focused { return distance <= 1 ? 0.66 : 0.46 }
        return depth <= 1 ? 0.48 : depth == 2 ? 0.28 : 0.22
    }

    private var focusAnimation: Animation? {
        guard focused else { return nil }
        return .spring(response: 0.48, dampingFraction: 0.84).delay(Double(depth) * 0.045)
    }
    @Environment(\.colorScheme) private var colorScheme

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    nonisolated static let defaultFontSize: CGFloat = 30
    /// Where the line sits: every line on the left unless Duet Sides is on.
    private var voice: LyricVoice { style.duetSides && line.voice == .duet ? .duet : .lead }

    private var alignment: HorizontalAlignment {
        switch voice {
        case .lead: .leading
        case .duet: .trailing
        case .together: .center
        }
    }

    private var frameAlignment: Alignment {
        switch voice {
        case .lead: .leading
        case .duet: .trailing
        case .together: .center
        }
    }

    var body: some View {
        VStack(alignment: alignment, spacing: 6) {
            if line.isWordTimed {
                // The resting words and the sung line swap at once, never crossfading: the resting
                // copy is fully inked (the row's own fade dims it), so a crossfade under the row's
                // spring lit the whole line for a moment before it filled from its first word.
                if isCurrent {
                    KaraokeLine(line: line, offset: offset, alignment: alignment, style: style, player: player)
                        .transition(.identity)
                } else {
                    VStack(alignment: alignment, spacing: 6) {
                        WordFlow(alignment: alignment, spacing: style.spacing) {
                            ForEach(Array(line.words.enumerated()), id: \.offset) { _, word in
                                Text(word.text).font(style.font).layoutValue(key: SpaceAfter.self, value: word.spaceAfter)
                            }
                        }
                        if style.showsBackingVocals, !line.background.isEmpty {
                            WordFlow(alignment: alignment, spacing: style.backgroundSpacing) {
                                ForEach(Array(line.background.enumerated()), id: \.offset) { _, word in
                                    Text(word.text).font(style.backgroundFont).layoutValue(key: SpaceAfter.self, value: word.spaceAfter)
                                }
                            }
                            .opacity(0.7)
                        }
                    }
                    .transition(.identity)
                }
            } else {
                Text(line.text.isEmpty ? "♪" : line.text)
                    .font(style.font)
                    .multilineTextAlignment(voice == .duet ? .trailing : voice == .together ? .center : .leading)
                    // Line-timed lyrics light as a whole line; no word fill is invented for them.
                    .shadow(color: Color.white.opacity(isCurrent && colorScheme == .dark ? 0.24 : 0), radius: 2.5)
            }
            if let extra {
                Text(extra)
                    .font(style.extraFont)
                    .foregroundStyle(Color.primary.opacity(0.7))
                    .multilineTextAlignment(voice == .duet ? .trailing : voice == .together ? .center : .leading)
                    .transition(.opacity)
            }
        }
        .foregroundStyle(Color.primary)
        .frame(maxWidth: .infinity, alignment: frameAlignment)
        // A duet's sides stop short of each other, so a wrapped line still reads as its singer's.
        .padding(voice == .duet ? .leading : .trailing, style.duetSides && hasDuet && voice != .together ? 44 : 0)
        // One layer before it fades: in the Mac's side panel the text is blended with the panel
        // behind it, and line by line that blend ignored the fade, so the lines either side of the
        // sung one stayed fully lit.
        .compositingGroup()
        .opacity(inkOpacity)
        .blur(radius: min(5, CGFloat(depth) * 2))
        .scaleEffect(1 - CGFloat(depth) * 0.018,
                     anchor: UnitPoint(x: voice == .duet ? 1 : voice == .together ? 0.5 : 0, y: 0.5))
        .offset(y: CGFloat(depth) * 2)
        .animation(focusAnimation, value: depth)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(extra.map { "\(line.text), \($0)" } ?? line.text)
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }
}

/// The line being sung, redrawn every frame while the song plays.
private struct KaraokeLine: View {
    let line: LyricLine
    let offset: TimeInterval
    let alignment: HorizontalAlignment
    let style: LyricsStyle
    let player: Player
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @Environment(\.playerLowPower) private var lowPower
    @Environment(\.scenePhase) private var phase
    private var motion: Bool { style.motion && !reduceMotion }

    var body: some View {
        TimelineView(.animation(minimumInterval: motion && !lowPower ? nil : 1.0 / 30, paused: !player.wantsToPlay || phase != .active)) { context in
            let time = player.position(at: context.date) - offset
            VStack(alignment: alignment, spacing: 6) {
                WordFlow(alignment: alignment, spacing: style.spacing) {
                    ForEach(Array(line.words.enumerated()), id: \.offset) { _, word in
                        KaraokeWord(word: word, time: time, font: style.font, lift: motion ? 2.5 : 0, swells: motion)
                            .layoutValue(key: SpaceAfter.self, value: word.spaceAfter)
                    }
                }
                if style.showsBackingVocals, !line.background.isEmpty {
                    WordFlow(alignment: alignment, spacing: style.backgroundSpacing) {
                        ForEach(Array(line.background.enumerated()), id: \.offset) { _, word in
                            KaraokeWord(word: word, time: time, font: style.backgroundFont, lift: motion ? 1.5 : 0, swells: false)
                                .layoutValue(key: SpaceAfter.self, value: word.spaceAfter)
                        }
                    }
                    .opacity(0.8)
                }
            }
        }
    }
}

/// Keep a sustained note bright until its release, independent of frame rate
/// and seek history. Very short syllables retain just the regular fill.
nonisolated enum VocalHold {
    static func strength(elapsed: Double, duration: Double) -> Double {
        guard duration > 0.32, elapsed > 0, elapsed < duration else { return 0 }
        func smooth(_ value: Double) -> Double {
            let x = min(1, max(0, value))
            return x * x * (3 - 2 * x)
        }
        let weight = smooth((duration - 0.32) / 0.48)
        let attack = smooth(elapsed / min(0.4, duration * 0.48))
        let release = smooth((duration - elapsed) / min(0.22, duration * 0.28))
        return weight * attack * release
    }
}

/// One word: unsung it is dim; as it is sung the bright copy is revealed from the
/// left edge with a soft front, so the fill moves through the word with the voice.
private struct KaraokeWord: View {
    let word: LyricWord
    let time: TimeInterval
    let font: Font
    var lift: CGFloat
    var swells: Bool
    @Environment(\.layoutDirection) private var direction
    @Environment(\.colorScheme) private var colorScheme

    /// How long a word takes to rise, in seconds; it keeps rising after the next word starts, so a line moves as a ripple.
    private static let riseDuration: TimeInterval = 0.65
    var body: some View {
        let fill = min(1, max(0, (time - word.start) / word.duration))
        let rise = min(1, max(0, (time - word.start) / Self.riseDuration))
        // Ease out: quick at first, settling gently.
        let eased = 1 - pow(1 - rise, 3)
        let sustain = swells ? VocalHold.strength(elapsed: time - word.start, duration: word.duration) : 0
        // Brief overlaps bridge adjacent syllables, including very short words.
        let enter = min(1, max(0, (time - word.start + 0.09) / 0.15))
        let leave = min(1, max(0, (word.end - time + 0.18) / 0.21))
        let energy = swells && colorScheme == .dark ? enter * leave : 0

        Text(word.text)
            .font(font)
            .foregroundStyle(Color.primary.opacity(0.38))
            .fixedSize()
            .overlay {
                Text(word.text)
                    .font(font)
                    .foregroundStyle(Color.primary)
                    .fixedSize()
                    .mask {
                        if swells && fill > 0 && fill < 1 {
                            Rectangle().fill(.white)
                                .colorEffect(ShaderLibrary.lyricFront(.boundingRect, .float(Float(fill))))
                                .scaleEffect(x: direction == .rightToLeft ? -1 : 1, y: 1)
                        } else {
                            FillMask(progress: fill)
                        }
                    }
                    // Only the revealed glyphs cast light. Empty space stays transparent.
                    .shadow(color: .white.opacity((0.27 + 0.46 * sustain) * energy),
                            radius: 2.4 + 3.6 * sustain)
            }
            // Stretch the ink, keeping the measured word width stable during a hold.
            .scaleEffect(x: 1 + 0.075 * sustain, y: 1 + 0.18 * sustain, anchor: .bottom)
            .offset(y: -lift * (eased + sustain * 0.65))
    }
}

/// Opaque up to `progress` across the width, with a soft front edge.
private struct FillMask: View {
    let progress: Double
    private static let feather = 0.35

    var body: some View {
        // The front runs from -feather to 1 so the word is fully clear at 0 and fully filled at 1.
        let front = progress * (1 + Self.feather)
        LinearGradient(stops: [.init(color: .black, location: max(0, front - Self.feather)),
                               .init(color: .clear, location: min(1, max(front, 0.0001)))],
                       startPoint: .leading, endPoint: .trailing)
    }
}

/// Whether a space follows a word in a `WordFlow`; false between syllables of one word.
nonisolated struct SpaceAfter: LayoutValueKey {
    static let defaultValue = true
}

/// Words set left to right and wrapped like text, so a line breaks the same way
/// whether it is being sung or resting.
struct WordFlow: Layout {
    var alignment: HorizontalAlignment = .leading
    /// The width of a space in the lyric font; a quarter of its size.
    var spacing: CGFloat = LyricRow.defaultFontSize * 0.25
    var lineSpacing: CGFloat = 2

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        let width = rows.map(\.width).max() ?? 0
        let height = rows.map(\.height).reduce(0, +) + lineSpacing * CGFloat(max(rows.count - 1, 0))
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(width: bounds.width, subviews: subviews) {
            var x: CGFloat
            switch alignment {
            case .trailing: x = bounds.maxX - row.width
            case .center: x = bounds.midX - row.width / 2
            default: x = bounds.minX
            }
            for item in row.items {
                // Placed at its own size: proposing exactly the measured width can truncate a word to "…".
                subviews[item.index].place(at: CGPoint(x: x, y: y + row.height - item.size.height), proposal: .unspecified)
                x += item.size.width + item.gap
            }
            y += row.height + lineSpacing
        }
    }

    private struct Item { var index: Int; var size: CGSize; var gap: CGFloat }
    private struct Row { var items: [Item] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    /// Breaks only where there is a space, so a word split into syllables never wraps mid-word.
    private func arrange(width: CGFloat, subviews: Subviews) -> [Row] {
        // Group syllables into whole words first.
        var words: [[Item]] = [[]]
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let joins = !subviews[index][SpaceAfter.self]
            words[words.count - 1].append(Item(index: index, size: size, gap: joins ? 0 : spacing))
            if !joins { words.append([]) }
        }
        var rows: [Row] = [Row()]
        func place(_ word: [Item]) {
            let wordWidth = word.dropLast().reduce(0) { $0 + $1.size.width + $1.gap } + (word.last?.size.width ?? 0)
            let current = rows[rows.count - 1]
            let needed = current.items.isEmpty ? wordWidth : current.width + (current.items.last?.gap ?? 0) + wordWidth
            if needed > width, !current.items.isEmpty { rows.append(Row()) }
            var row = rows[rows.count - 1]
            if let last = row.items.last { row.width += last.gap }
            for item in word {
                row.items.append(item)
                row.width += item.size.width + (item.index == word.last?.index ? 0 : item.gap)
                row.height = max(row.height, item.size.height)
            }
            rows[rows.count - 1] = row
        }
        for word in words where !word.isEmpty {
            let wordWidth = word.dropLast().reduce(0) { $0 + $1.size.width + $1.gap } + (word.last?.size.width ?? 0)
            // Japanese and Chinese have no spaces, so a whole line can be one "word": wider than
            // the line, it breaks between its syllables, as those languages break anywhere.
            if wordWidth > width, word.count > 1 {
                for item in word { place([item]) }
            } else {
                place(word)
            }
        }
        return rows.filter { !$0.items.isEmpty }
    }
}

/// Placeholder lines that shimmer while lyrics load.
struct LyricsLoading: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            ForEach([0.82, 0.64, 0.9, 0.5, 0.72], id: \.self) { fraction in
                GeometryReader { geometry in
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(Color.primary.opacity(0.14))
                        .frame(width: geometry.size.width * fraction)
                }
                .frame(height: 26)
            }
        }
        .padding(.top, 16)
        .shimmer()
        .frame(maxHeight: .infinity, alignment: .top)
        .accessibilityLabel("Loading lyrics")
    }
}

/// The lyric settings a line is drawn with.
struct LyricsStyle {
    var fontSize: CGFloat
    var motion: Bool
    var showsBackingVocals: Bool
    var duetSides: Bool

    @MainActor
    init(_ settings: AppSettings) {
        fontSize = settings.lyricsSize.fontSize
        motion = settings.lyricsMotion
        showsBackingVocals = settings.showsBackingVocals
        duetSides = settings.duetSides
    }

    var font: Font { .system(size: fontSize, weight: .bold) }
    var backgroundFont: Font { .system(size: fontSize * 0.7, weight: .semibold) }
    /// A translation or pronunciation under a line.
    var extraFont: Font { .system(size: fontSize * 0.6, weight: .semibold) }
    /// A space is about a quarter of the type size.
    var spacing: CGFloat { fontSize * 0.25 }
    var backgroundSpacing: CGFloat { fontSize * 0.7 * 0.25 }
}
