import PainelModel
import PainelWidgets
import SwiftUI

/// Opções próprias de um widget, conforme `WidgetKind.editableOptions`.
struct WidgetFields: View {
    @Binding var widget: WidgetTile
    let catalog: MacCatalog
    @State private var choosesCity = false
    @State private var choosesZone = false

    private var keys: [String] { widget.kind.editableOptions }

    var body: some View {
        Group {
            if keys.contains(WidgetOption.city) {
                let city = widget.options[WidgetOption.city] ?? loc("Choose…")
                ChoiceRow(title: loc("City"), spokenValue: city, action: { choosesCity = true }) { Text(city) }
            }
            if keys.contains(WidgetOption.timeZone) {
                let zone = widget.options[WidgetOption.timeZone].flatMap(TimeZone.init(identifier:)).map { $0.city() } ?? loc("Choose…")
                ChoiceRow(title: loc("Time Zone"), spokenValue: zone, action: { choosesZone = true }) { Text(zone) }
            }
            if keys.contains(WidgetOption.title) {
                NameField(title: loc("Name"), text: option(WidgetOption.title), prompt: String(localized: widget.kind.title))
            }
            if keys.contains(WidgetOption.minutes) {
                MinutesRow(title: widget.kind == .pomodoro ? loc("Focus") : loc("Duration"), text: option(WidgetOption.minutes), fallback: widget.kind == .pomodoro ? 25 : 5)
            }
            if keys.contains(WidgetOption.breakMinutes) {
                MinutesRow(title: loc("Break"), text: option(WidgetOption.breakMinutes), fallback: 5)
            }
            if keys.contains(WidgetOption.uses24h) {
                Picker(loc("Hours"), selection: option(WidgetOption.uses24h)) {
                    Text(loc("As on This Device")).tag("")
                    Text(loc("24 hours")).tag("true")
                    Text(loc("12 hours")).tag("false")
                }
            }
            if keys.contains(WidgetOption.showsSeconds) {
                Toggle(loc("Show Seconds"), isOn: Binding(get: { widget.options[WidgetOption.showsSeconds] == "true" }, set: { widget.options[WidgetOption.showsSeconds] = $0 ? "true" : nil }))
            }
            if keys.contains(WidgetOption.text) {
                TextField(loc("Text"), text: option(WidgetOption.text), prompt: Text(loc("Write your note")), axis: .vertical).lineLimit(4...12)
            }
            if keys.contains(WidgetOption.photos) { PhotoFields(list: option(WidgetOption.photos), catalog: catalog) }
            if widget.kind.usesFace {
                Picker(loc("Display"), selection: $widget.variant) {
                    Text(loc("From the Theme")).tag(0)
                    ForEach(Array(WidgetFace.allCases.enumerated()), id: \.element) { index, face in Text(face.title).tag(index + 1) }
                }
            }
        }
        .sheet(isPresented: $choosesCity) { CityPicker { widget.options.merge($0.options) { $1 } } }
        .sheet(isPresented: $choosesZone) { TimeZonePicker { widget.options[WidgetOption.timeZone] = $0.identifier } }
    }

    /// Vazio apaga a opção, para o widget voltar ao valor de origem.
    private func option(_ key: String) -> Binding<String> {
        Binding(get: { widget.options[key] ?? "" }, set: { widget.options[key] = $0.isEmpty ? nil : $0 })
    }
}

private struct MinutesRow: View {
    let title: String
    @Binding var text: String
    let fallback: Int

    var body: some View {
        let minutes = Binding(get: { Double(text).flatMap { Int(exactly: $0.rounded()) } ?? fallback }, set: { text = String($0) })
        Stepper(value: minutes, in: 1...240) {
            LabeledContent(title, value: Duration.seconds(minutes.wrappedValue * 60).formatted(.units(allowed: [.minutes], width: .abbreviated)))
        }
    }
}

private struct PhotoFields: View {
    /// `assetID` separados por vírgulas.
    @Binding var list: String
    let catalog: MacCatalog
    private static let limit = 20

    private var ids: [String] { list.split(separator: ",").map(String.init) }

    var body: some View {
        if !ids.isEmpty {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 64), spacing: 10)], spacing: 10) {
                ForEach(Array(ids.enumerated()), id: \.element) { index, id in
                    Menu {
                        if index > 0 { Button(loc("Move Earlier"), systemImage: "arrow.left") { move(index, -1) } }
                        if index < ids.count - 1 { Button(loc("Move Later"), systemImage: "arrow.right") { move(index, 1) } }
                        Button(loc("Remove"), systemImage: "trash", role: .destructive) { list = ids.filter { $0 != id }.joined(separator: ",") }
                    } label: { IconThumb(icon: .image(assetID: id), catalog: catalog, side: 60) }
                    .buttonStyle(.plain)
                    .accessibilityLabel(loc("Photo \(index + 1)"))
                }
            }
        }
        if catalog.storeImage != nil, ids.count < Self.limit {
            ImageImporter(catalog: catalog, limit: Self.limit - ids.count) { new in
                list = (ids + new.filter { !ids.contains($0) }).joined(separator: ",")
            }
        }
    }

    private func move(_ index: Int, _ offset: Int) {
        var ids = ids
        ids.swapAt(index, index + offset)
        list = ids.joined(separator: ",")
    }
}

/// Procura de cidades pelo nome, na Open-Meteo.
private struct CityPicker: View {
    let choose: (City) -> Void
    @State private var search = ""
    @State private var state = Search.idle
    @Environment(\.dismiss) private var dismiss

    private enum Search { case idle, searching, found([City]), failed }

    var body: some View {
        SheetFrame(title: loc("Choose a City"), search: $search) {
            List {
                if case .found(let cities) = state {
                    ForEach(cities) { city in
                        Button {
                            choose(city)
                            dismiss()
                        } label: {
                            VStack(alignment: .leading) {
                                Text(city.name)
                                Text([city.region, city.country].compactMap { $0 }.joined(separator: ", ")).font(.caption).foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(.rect)
                        }
                    }
                }
            }
            .buttonStyle(.plain)
            .overlay { message }
            .searchable(text: $search, prompt: loc("City name"))
            .task(id: search) { await find() }
        }
    }

    @ViewBuilder private var message: some View {
        switch state {
        case .idle:
            ContentUnavailableView(loc("Search for a City"), systemImage: "mappin.and.ellipse", description: Text(loc("Only the name you type is sent, to Open-Meteo. The app does not ask for your location.")))
        case .searching: ProgressView()
        case .found(let cities): if cities.isEmpty { ContentUnavailableView.search(text: search) }
        case .failed:
            ContentUnavailableView {
                Label(loc("Search Unavailable"), systemImage: "wifi.exclamationmark")
            } description: { Text(loc("Check the internet connection and try again.")) } actions: {
                Button(loc("Try Again")) { Task { await find() } }
            }
        }
    }

    private func find() async {
        guard search.trimmingCharacters(in: .whitespaces).count > 1 else { state = .idle; return }
        // Espera que se pare de escrever.
        try? await Task.sleep(for: .milliseconds(400))
        guard !Task.isCancelled else { return }
        state = .searching
        do {
            let cities = try await City.find(search)
            if !Task.isCancelled { state = .found(cities) }
        } catch { if !Task.isCancelled { state = .failed } }
    }
}

extension TimeZone {
    /// Cidade na língua do aparelho, tal como o widget a mostra: "Europe/Lisbon" -> "Lisboa".
    func city(locale: Locale = .current) -> String { Date.now.formatted(Date.FormatStyle(locale: locale, timeZone: self).timeZone(.exemplarLocation)) }

    /// "America/Sao_Paulo" -> "America/Sao Paulo".
    fileprivate var plainName: String { identifier.replacing("_", with: " ") }
}

/// Fuso horário com os nomes por que se pode procurar.
struct ZoneChoice: Identifiable {
    let zone: TimeZone, city: String, name: String
    /// O identificador e os dos fusos com a mesma cidade, para "New York" servir em qualquer língua.
    let aliases: [String]
    var id: String { zone.identifier }

    static let all = list(locale: .current)

    static func list(locale: Locale) -> [ZoneChoice] {
        let zones = TimeZone.knownTimeZoneIdentifiers.filter { $0.contains("/") }.compactMap(TimeZone.init(identifier:))
        // Vários identificadores antigos dão a mesma cidade: fica uma linha, com o que tem o nome dela.
        return Dictionary(grouping: zones) { $0.city(locale: locale) }
            .map { city, same in
                let english = same[0].city(locale: Locale(identifier: "en_US")), zone = same.first { $0.plainName.hasSuffix(english) } ?? same[0]
                return ZoneChoice(zone: zone, city: city, name: zone.localizedName(for: .generic, locale: locale) ?? zone.identifier, aliases: same.map(\.plainName))
            }
            .sorted { $0.city.compare($1.city, locale: locale) == .orderedAscending }
    }

    func matches(_ search: String) -> Bool { ([city, name] + aliases).contains { $0.localizedStandardContains(search) } }
}

private struct TimeZonePicker: View {
    let choose: (TimeZone) -> Void
    @State private var search = ""
    @Environment(\.dismiss) private var dismiss

    private var found: [ZoneChoice] { search.isEmpty ? ZoneChoice.all : ZoneChoice.all.filter { $0.matches(search) } }

    var body: some View {
        SheetFrame(title: loc("Choose a Time Zone"), search: $search) {
            List(found) { choice in
                Button {
                    choose(choice.zone)
                    dismiss()
                } label: {
                    HStack {
                        VStack(alignment: .leading) {
                            Text(choice.city)
                            Text(choice.name).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(Date.now, format: Date.FormatStyle(time: .shortened, timeZone: choice.zone)).monospacedDigit().foregroundStyle(.secondary)
                    }
                    .contentShape(.rect)
                }
            }
            .buttonStyle(.plain)
            .overlay { if found.isEmpty { ContentUnavailableView.search(text: search) } }
            .searchable(text: $search, prompt: loc("City or time zone"))
        }
    }
}
