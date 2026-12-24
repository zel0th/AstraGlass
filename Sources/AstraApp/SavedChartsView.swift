import SwiftUI

struct SavedChartsView: View {
    @ObservedObject var model: WorkspaceModel
    @StoredState private var query = ""
    @StoredState private var deletion: StoredChart?
    @StoredState private var categoryFilter: ChartCategory?
    @StoredState private var favoritesOnly = false
    @StoredState private var comparisonBaseID: UUID?
    private var comparisonBase: StoredChart? {
        model.savedCharts.first { $0.id == comparisonBaseID }
    }
    private var results: [StoredChart] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return model.savedCharts.filter { item in
            (!favoritesOnly || item.isFavorite) && (categoryFilter == nil || item.category == categoryFilter) &&
            (needle.isEmpty || (item.chart.title + " " + item.chart.place + " " + WorkspaceModel.dateSummary(for: item.chart.input)).localizedCaseInsensitiveContains(needle))
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            SectionHeading(eyebrow: L10n.text("Локальная база", "Local database"),
                           title: L10n.text("Мои карты", "My charts"),
                           subtitle: L10n.text("Карты сохраняются автоматически после применения данных. Откройте любую для повторного расчёта.", "Charts are saved automatically when you apply their details. Open any chart to calculate it again."))
            HStack {
                Button { model.importChartDatabase() } label: { Label(L10n.text("Импорт базы…", "Import database…"), systemImage: "square.and.arrow.down") }
                Button { model.exportChartDatabase() } label: { Label(L10n.text("Экспорт базы…", "Export database…"), systemImage: "square.and.arrow.up") }
                Button { model.restoreChartDatabase() } label: { Label(L10n.text("Восстановить…", "Restore…"), systemImage: "clock.arrow.circlepath") }
                Spacer()
            }
            if let notice = model.databaseNotice {
                Text(notice).font(.callout).foregroundStyle(.secondary)
            }
            HStack {
                TextField(L10n.text("Название, место или дата", "Title, place or date"), text: $query).textFieldStyle(.roundedBorder)
                Button(L10n.text("Новая карта", "New chart")) { model.newChart() }
                Button { model.reloadCharts() } label: { Image(systemName: "arrow.clockwise") }
                    .help(L10n.text("Обновить список", "Refresh list"))
            }
            HStack {
                Picker(L10n.text("Категория", "Category"), selection: $categoryFilter) {
                    Text(L10n.text("Все карты", "All charts")).tag(ChartCategory?.none)
                    ForEach(ChartCategory.allCases) { category in Text(category.title).tag(Optional(category)) }
                }.fixedSize()
                Toggle(L10n.text("Избранное", "Favorites"), isOn: $favoritesOnly).toggleStyle(.switch)
                Spacer()
            }
            if let base = comparisonBase {
                HStack {
                    Label(L10n.text("Основная для сравнения: ", "Comparison primary: ") + base.chart.title,
                          systemImage: "circle.hexagongrid")
                    Spacer()
                    Button(L10n.text("Отмена", "Cancel")) { comparisonBaseID = nil }
                }.font(.callout).padding(10).background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
            }
            if results.isEmpty {
                EmptyPanel(title: model.savedCharts.isEmpty ? L10n.text("Нет сохранённых карт", "No saved charts") : L10n.text("Карты не найдены", "No matching charts"),
                           description: model.savedCharts.isEmpty ? L10n.text("Создайте карту или сохраните текущую кнопкой на панели.", "Create a chart or save the current chart using the toolbar.") : L10n.text("Измените запрос или фильтр.", "Change the search or filters."), symbol: "tray")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(results) { item in
                    HStack(spacing: 16) {
                        Image(systemName: "circle.hexagongrid").foregroundStyle(AstroStyle.accent).font(.title2)
                        VStack(alignment: .leading, spacing: 5) {
                            Text(item.chart.title).font(.headline)
                            Text(item.chart.place + " · " + WorkspaceModel.dateSummary(for: item.chart.input)).font(.subheadline).foregroundStyle(.secondary)
                            Text((item.category.map { $0.title + " · " } ?? "") + houseSystemName(item.chart.input.houseSystem)).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button {
                            model.setChartMetadata(item, category: item.category, favorite: !item.isFavorite)
                        } label: { Image(systemName: item.isFavorite ? "star.fill" : "star") }
                            .buttonStyle(.borderless)
                            .help(item.isFavorite ? L10n.text("Убрать из избранного", "Remove from favorites") : L10n.text("Добавить в избранное", "Add to favorites"))
                            .accessibilityLabel(item.isFavorite ? L10n.text("Убрать из избранного", "Remove from favorites") : L10n.text("Добавить в избранное", "Add to favorites"))
                        Menu {
                            Button(L10n.text("Без категории", "Uncategorized")) {
                                model.setChartMetadata(item, category: nil, favorite: item.isFavorite)
                            }
                            ForEach(ChartCategory.allCases) { category in
                                Button(category.title) { model.setChartMetadata(item, category: category, favorite: item.isFavorite) }
                            }
                        } label: { Image(systemName: "tag") }
                        .help(L10n.text("Категория", "Category"))
                        if let base = comparisonBase, base.id != item.id {
                            Button(L10n.text("Сравнить", "Compare")) {
                                comparisonBaseID = nil
                                model.compareStoredCharts(primary: base, secondary: item)
                            }
                        } else {
                            Button(L10n.text("Для сравнения", "For comparison")) { comparisonBaseID = item.id }
                                .disabled(comparisonBaseID == item.id)
                        }
                        Button(L10n.text("Открыть", "Open")) { model.openStoredChart(item) }
                    }.padding(.vertical, 9).contentShape(Rectangle())
                        .onTapGesture(count: 2) { model.openStoredChart(item) }
                        .contextMenu {
                            Button(L10n.text("Открыть", "Open")) { model.openStoredChart(item) }
                            Button(L10n.text("Открыть как вторую карту", "Open as second chart")) { model.openStoredChart(item, secondary: true) }
                            Divider()
                            Button(L10n.text("Удалить из базы…", "Remove from database…"), role: .destructive) { deletion = item }
                        }
                }.listStyle(.inset).buttonStyle(.borderless)
            }
            HStack {
                Text(L10n.text("\(model.savedCharts.count) карт · JSON", "\(model.savedCharts.count) charts · JSON")).font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button(L10n.text("Показать файл базы", "Show database file")) { model.revealChartDatabase() }
                    .disabled(model.savedCharts.isEmpty)
            }
        }.padding(28)
            .confirmationDialog(L10n.text("Удалить сохранённую карту?", "Remove the saved chart?"), isPresented: Binding(get: { deletion != nil }, set: { if !$0 { deletion = nil } })) {
                Button(L10n.text("Удалить", "Remove"), role: .destructive) {
                    if let deletion { model.removeStoredChart(deletion) }; deletion = nil
                }
            } message: { Text(deletion?.chart.title ?? "") }
    }
}
