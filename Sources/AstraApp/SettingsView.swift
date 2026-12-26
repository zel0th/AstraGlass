import SwiftUI

struct SettingsView: View {
    @ObservedObject var model: WorkspaceModel
    @AppStorage("appearance") private var appearance = "system"
    @AppStorage("appLanguage") private var appLanguage = "system"

    @AppStorage("defaultAccountsForDaylightSavingTime") private var defaultAccountsForDST = true

    @StoredState private var zoneVersion = TimeZoneHistory.app.version
    @StoredState private var updatingTimeZones = false
    @StoredState private var timeZoneUpdateError: String?

    var body: some View {
        TabView {
            general.tabItem { Label(L10n.text("Основные", "General"), systemImage: "gearshape") }
            objects.tabItem { Label(L10n.text("Планеты и точки", "Planets & points"), systemImage: "sparkles") }
            stars.tabItem { Label(L10n.text("Звёзды"), systemImage: "star") }
            aspects.tabItem { Label(L10n.text("Аспекты", "Aspects"), systemImage: "point.3.connected.trianglepath.dotted") }
        }
        .padding(20)
        .frame(width: 760, height: 560)
    }

    private var general: some View {
        VStack(alignment: .leading, spacing: 24) {
            Grid(alignment: .leading, horizontalSpacing: 28, verticalSpacing: 20) {
                GridRow {
                    Text(L10n.text("Язык", "Language"))
                    Picker("", selection: $appLanguage) {
                        Text(L10n.text("Автоматически", "Automatic")).tag("system")
                        Text("Русский").tag("ru")
                        Text("English").tag("en")
                    }.labelsHidden().frame(width: 280)
                }
                GridRow {
                    Text(L10n.text("Оформление", "Appearance"))
                    Picker("", selection: $appearance) {
                        Text(L10n.text("Как в macOS", "System")).tag("system")
                        Text(L10n.text("Светлое", "Light")).tag("light")
                        Text(L10n.text("Тёмное", "Dark")).tag("dark")
                    }.labelsHidden().frame(width: 280)
                }
            }
            Divider()
            VStack(alignment: .leading, spacing: 8) {
                Toggle(L10n.text("Учитывать переходы на летнее и зимнее время", "Account for daylight-saving transitions"),
                       isOn: $defaultAccountsForDST)
                Text(L10n.text("По умолчанию для новых карт с автоматическим часовым поясом. Используются правила города на дату карты.",
                               "Default for new charts with an automatic time zone. Uses the city’s rules on the chart date."))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 10) {
                Button(L10n.text("Обновить часовые пояса", "Update IANA time-zone database")) {
                    updateTimeZoneHistory()
                }
                .disabled(updatingTimeZones)
                if updatingTimeZones {
                    ProgressView().controlSize(.small)
                        .accessibilityLabel(L10n.text("Обновление базы IANA", "Updating IANA database"))
                }
                Text(zoneVersion.map { "IANA " + $0 } ?? L10n.text("База macOS", "macOS database"))
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let timeZoneUpdateError {
                Text(timeZoneUpdateError).font(.caption).foregroundStyle(.red)
            }
            Divider()
            VStack(alignment: .leading, spacing: 12) {
                Text(L10n.text("Библиотека трактовок", "Interpretation library")).font(.headline)
                Button(L10n.text("Подключить тексты…", "Connect texts…")) { model.importLibrary() }
                if !InterpretationPack.available.isEmpty {
                    Picker(L10n.text("Набор текстов", "Text collection"), selection: Binding(get: { model.interpretationPack }, set: { model.selectInterpretationPack($0) })) {
                        ForEach(InterpretationPack.available) { pack in Text(pack.title).tag(pack) }
                    }
                }
                Text(L10n.text("\(model.library?.records.count ?? 0) разделов из \(model.library?.sources.count ?? 0) источников. Выбранный набор используется в трактовках карты, библиотеке и PDF. Точные описания звёзд из Робсона добавляются независимо от выбора.", "\(model.library?.records.count ?? 0) sections from \(model.library?.sources.count ?? 0) sources. The selected collection is used in chart interpretations, the library and PDF. Exact Robson star passages are included independently of the selection."))
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Text(L10n.text("Можно выбрать interpretations.json или прежнюю личную копию AstraGlass.app. Подключённые тексты хранятся отдельно от приложения и сохраняются при его замене.", "Choose interpretations.json or a previous personal AstraGlass.app. Connected texts are stored separately and remain available when you replace the app."))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }.padding(24)
    }

    private func updateTimeZoneHistory() {
        updatingTimeZones = true
        timeZoneUpdateError = nil
        Task {
            defer { updatingTimeZones = false }
            do {
                let history = TimeZoneHistory.app
                zoneVersion = try await Task.detached(priority: .utility) { try await history.update() }.value
            } catch {
                timeZoneUpdateError = L10n.text("Не удалось обновить базу IANA. Прежняя база осталась доступна.",
                                               "Unable to update the IANA database. The previous database remains available.")
            }
        }
    }

    private var objects: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(L10n.text("Учитывать на карте", "Include in the chart")).font(.headline)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), alignment: .leading), count: 3), alignment: .leading, spacing: 14) {
                ForEach(ChartPreferences.objectIDs, id: \.self) { id in
                    Toggle(isOn: objectBinding(id)) {
                        HStack(spacing: 8) {
                            Text(AstroStyle.glyph(id)).font(AstroStyle.symbolFont(size: 26)).lineLimit(1).frame(width: 34, height: 28).foregroundStyle(AstroStyle.objectColor(id))
                            Text(AstroStyle.name(id))
                        }
                    }.toggleStyle(.checkbox)
                }
            }
            Divider()
            Text(L10n.text("Эфемериды Хирона встроены для 1800–2399 годов. Если данных нет, объект отмечается как недоступный и не получает вымышленного положения.", "Chiron ephemeris files for 1800–2399 are built in. Objects without data are marked unavailable and are not assigned an estimated position."))
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button(L10n.text("Основные планеты и узлы", "Main planets and lunar nodes")) {
                model.preferences.enabledObjects = ChartPreferences.defaults.enabledObjects
            }
        }.padding(24)
    }

    private var stars: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle(L10n.text("Показывать звёзды на карте"), isOn: Binding(get: { model.preferences.showsFixedStars }, set: { enabled in
                var value = model.preferences; value.showsFixedStars = enabled; model.preferences = value
            }))
            Text(L10n.text("Выберите отдельные объекты или весь стандартный каталог. Раздел «Звёзды» рассчитывает все 50 независимо от этой настройки.",
                           "Choose individual entries or the full standard catalog. The Stars research section calculates all 50 independently of this setting."))
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Stepper(value: Binding(get: { FixedStarCatalog.normalizedOrb(model.preferences.starOrb) }, set: { orb in
                    var value = model.preferences; value.starOrb = FixedStarCatalog.normalizedOrb((orb * 10).rounded() / 10); model.preferences = value
                }), in: 0.1...3.0, step: 0.1) {
                    Text(String(format: L10n.text("Орбис соединений со звёздами: %.1f°", "Star conjunction orb: %.1f°"), model.preferences.starOrb))
                        .monospacedDigit()
                }.fixedSize()
                Spacer()
                Button(L10n.text("Все", "All")) { var value = model.preferences; value.enabledStars = FixedStarCatalog.ids; model.preferences = value }
                Button(L10n.text("Ни одного", "None")) { var value = model.preferences; value.enabledStars = []; model.preferences = value }
            }
            Divider()
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), alignment: .leading), count: 3), alignment: .leading, spacing: 11) {
                    ForEach(FixedStarCatalog.entries) { star in
                        Toggle(isOn: Binding(get: { model.preferences.enabledStars.contains(star.id) }, set: { enabled in
                            var value = model.preferences
                            if enabled { value.enabledStars.insert(star.id) } else { value.enabledStars.remove(star.id) }
                            model.preferences = value
                        })) { Text(star.name).lineLimit(2) }.toggleStyle(.checkbox)
                    }
                }.padding(.vertical, 4)
            }
            Text(L10n.text("На нативной карте учитываются только соединения звезда–планета или точка. Соединения можно отключить в настройках аспектов.",
                           "The native chart includes only star–planet or point conjunctions. Disable conjunctions in Aspect settings if desired."))
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }.padding(24)
    }

    private var aspects: some View {
        VStack(alignment: .leading, spacing: 16) {
            aspectGroup(title: L10n.text("Мажорные", "Major"), major: true)
            Divider()
            aspectGroup(title: L10n.text("Минорные", "Minor"), major: false)
            Spacer(minLength: 0)
            Text(L10n.text("Выбор применяется к кругу, таблицам, сравнительным расчётам, графике и экспорту.", "These choices apply to the wheel, tables, comparisons, graphics and export."))
                .font(.caption).foregroundStyle(.secondary)
        }.padding(24)
    }

    private func aspectGroup(title: String, major: Bool) -> some View {
        let definitions = ChartPreferences.aspectDefinitions.filter { $0.isMajor == major }
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(title).font(.headline)
                Spacer()
                Button(L10n.text("Все", "All")) { setAspects(definitions.map(\.id), enabled: true) }
                Button(L10n.text("Ни одного", "None")) { setAspects(definitions.map(\.id), enabled: false) }
            }.controlSize(.small)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), alignment: .leading), count: 3), alignment: .leading, spacing: 10) {
                ForEach(definitions, id: \.id) { definition in
                    Toggle(L10n.text(definition.name, definition.nameEN), isOn: aspectBinding(definition.id)).toggleStyle(.checkbox)
                }
            }
        }
    }

    private func objectBinding(_ id: Int) -> Binding<Bool> {
        Binding(get: { model.preferences.enabledObjects.contains(id) }, set: { enabled in
            var value = model.preferences
            if enabled { value.enabledObjects.insert(id) } else { value.enabledObjects.remove(id) }
            model.preferences = value
        })
    }
    private func aspectBinding(_ id: Int) -> Binding<Bool> {
        Binding(get: { model.preferences.enabledAspects.contains(id) }, set: { setAspects([id], enabled: $0) })
    }
    private func setAspects(_ ids: [Int], enabled: Bool) {
        var value = model.preferences
        if enabled { value.enabledAspects.formUnion(ids) } else { value.enabledAspects.subtract(ids) }
        model.preferences = value
    }
}
