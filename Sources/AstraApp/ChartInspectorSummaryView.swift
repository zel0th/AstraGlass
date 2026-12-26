import SwiftUI

/// The upper pane has its own bounded scrolling area. Even a chart with every
/// supported object enabled cannot displace the aspect/interpretation pane.
struct ChartInspectorSummaryView: View {
    @ObservedObject var model: WorkspaceModel
    let data: ChartInspectorSummaryData
    let availableHeight: CGFloat
    @Binding var expanded: Bool
    @StoredState private var measuredHeight: CGFloat = 340
    @StoredState private var headerHeight: CGFloat = 35
    @StoredState private var tablesExpanded = true
    @StoredState private var distributionExpanded = true

    private var limit: CGFloat {
        ChartInspectorSummaryData.contentHeight(availableHeight: availableHeight,
            measuredHeight: measuredHeight, headerHeight: headerHeight, showingDetail: !model.showsAspectList)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { expanded.toggle() } label: {
                HStack(spacing: 7) {
                    Image(systemName: expanded ? "chevron.down" : "chevron.right")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(AstroStyle.accent)
                    Text(L10n.text("Данные карты", "Chart data")).font(.headline)
                    Spacer(minLength: 4)
                    Text(data.positions.count, format: .number)
                        .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }.contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(expanded ? L10n.text("Свернуть данные карты", "Collapse chart data") : L10n.text("Развернуть данные карты", "Expand chart data"))
            .accessibilityValue(expanded ? L10n.text("Развёрнуто", "Expanded") : L10n.text("Свёрнуто", "Collapsed"))
            .padding(.horizontal, 12).padding(.vertical, 8)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { headerHeight = $0 }

            if expanded {
                ScrollView {
                    VStack(alignment: .leading, spacing: 7) {
                        metadata
                        if data.fixedStarCount > 0 {
                            Button { model.section = .stars } label: {
                                Label(L10n.text("Звёзды на карте: \(data.fixedStarCount)", "Stars on chart: \(data.fixedStarCount)"), systemImage: "star")
                                    .font(.caption)
                            }.buttonStyle(.plain).foregroundStyle(AstroStyle.accent)
                        }
                        Divider()
                        DisclosureGroup(isExpanded: $tablesExpanded) {
                            tables.padding(.top, 5)
                        } label: {
                            Text(L10n.text("Куспиды и положения", "Cusps and positions"))
                                .font(.caption.weight(.semibold))
                        }
                        Divider()
                        DisclosureGroup(isExpanded: $distributionExpanded) {
                            distribution.padding(.top, 4)
                        } label: {
                            Text(L10n.text("Распределение видимых объектов", "Visible object distribution"))
                                .font(.caption.weight(.semibold))
                        }
                    }
                    .padding(.horizontal, 12).padding(.bottom, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { measuredHeight = $0 }
                }
                .scrollIndicators(.automatic)
                .frame(height: limit)
            }
        }
    }

    private var metadata: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(WorkspaceModel.dateSummary(for: data.input)).fontWeight(.medium)
            Text(data.place + " · " + coordinate(data.input.latitude, positive: "N", negative: "S")
                 + " · " + coordinate(data.input.longitude, positive: "E", negative: "W"))
            Text((data.input.sidereal ? L10n.text("Сидерический зодиак", "Sidereal zodiac")
                                       : L10n.text("Тропический зодиак", "Tropical zodiac"))
                 + " · " + houseSystemName(data.input.houseSystem))
            Text(data.engine + " · JD " + String(format: "%.5f", data.julianDay)).monospacedDigit()
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
        .textSelection(.enabled)
    }

    private func coordinate(_ value: Double, positive: String, negative: String) -> String {
        String(format: "%.4f°", abs(value)) + (value < 0 ? negative : positive)
    }

    private var tables: some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(L10n.text("Дома", "Houses")).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                ForEach(data.cusps) { cusp in
                    cuspRow(cusp)
                }
                if data.cusps.isEmpty { Text("—").foregroundStyle(.secondary) }
            }
            .frame(width: 92, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(L10n.text("Объекты", "Objects")).frame(maxWidth: .infinity, alignment: .leading)
                    Text("λ").frame(width: 70, alignment: .trailing)
                        .help(L10n.text("Эклиптическая долгота", "Ecliptic longitude"))
                    Text("β").frame(width: 44, alignment: .trailing)
                        .help(L10n.text("Эклиптическая широта", "Ecliptic latitude"))
                    Text("℞").frame(width: 12)
                        .help(L10n.text("Ретроградное движение", "Retrograde motion"))
                }
                .font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                ForEach(data.positions) { position in
                    positionRow(position)
                }
                if data.positions.isEmpty {
                    Text(L10n.text("Нет видимых объектов", "No visible objects"))
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func zodiacPosition(_ longitude: Double) -> some View {
        let sign = AstroStyle.sign(longitude)
        return HStack(spacing: 3) {
            Text(AstroStyle.signGlyphs[sign])
                .font(AstroStyle.symbolFont(size: 12))
                .foregroundStyle(AstroStyle.elementColors[sign % 4])
                .frame(width: 14)
            Text(AstroStyle.position(longitude))
                .font(.system(size: 10.5).monospacedDigit())
                .fixedSize(horizontal: true, vertical: false)
        }.fixedSize(horizontal: true, vertical: false)
    }

    private func cuspRow(_ cusp: ChartInspectorSummaryData.HouseCusp) -> some View {
        let label = L10n.text("Дом \(cusp.id)", "House \(cusp.id)") + " · "
            + AstroStyle.signNames[AstroStyle.sign(cusp.longitude)] + " · " + AstroStyle.position(cusp.longitude)
        return Button { model.selectHouse(cusp.id) } label: {
            HStack(spacing: 4) {
                Text(cusp.id, format: .number)
                    .font(.caption2.monospacedDigit().weight(.medium))
                    .frame(width: 18, alignment: .trailing)
                zodiacPosition(cusp.longitude)
                Spacer(minLength: 0)
            }
            .frame(height: 17)
            .contentShape(Rectangle())
            .background(model.selectedHouse == cusp.id ? AstroStyle.accent.opacity(0.16) : Color.clear,
                        in: RoundedRectangle(cornerRadius: 4))
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
        .accessibilityHint(L10n.text("Открыть трактовку дома", "Open house interpretation"))
    }

    private func positionRow(_ position: PlanetPosition) -> some View {
        let name = AstroStyle.name(position.id)
        let latitude = String(format: "%+.1f°", position.latitude)
        let motion = position.isRetrograde
            ? L10n.text("Ретроградное движение", "Retrograde motion")
            : L10n.text("Без ретроградности", "Not retrograde")
        let label = name + " · " + AstroStyle.signNames[position.sign] + " · " + AstroStyle.position(position.longitude)
            + " · " + L10n.text("Широта", "Latitude") + " " + latitude
            + " · " + L10n.text("Дом \(position.house)", "House \(position.house)") + " · " + motion
        return Button { model.selectPlanet(position.id) } label: {
            HStack(spacing: 4) {
                Text(AstroStyle.glyph(position.id))
                    .font(AstroStyle.symbolFont(size: 13))
                    .foregroundStyle(AstroStyle.objectColor(position.id))
                    .frame(width: 16)
                Text(name).font(.caption2).lineLimit(1).truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
                zodiacPosition(position.longitude).frame(width: 70, alignment: .trailing)
                Text(latitude).font(.system(size: 10.5).monospacedDigit())
                    .foregroundStyle(.secondary).frame(width: 44, alignment: .trailing)
                Text(position.isRetrograde ? "℞" : "·")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(position.isRetrograde ? AstroStyle.accent : Color.secondary)
                    .frame(width: 12)
            }
            .frame(height: 17)
            .contentShape(Rectangle())
            .background(model.selectedPlanet == position.id ? AstroStyle.accent.opacity(0.16) : Color.clear,
                        in: RoundedRectangle(cornerRadius: 4))
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
        .accessibilityHint(L10n.text("Открыть трактовку объекта", "Open object interpretation"))
    }

    private var distribution: some View {
        let e = data.elements, m = data.modalities, p = data.polarities, h = data.houseQualities
        return VStack(alignment: .leading, spacing: 3) {
            Text(L10n.text("Огонь \(e[0]) · Земля \(e[1]) · Воздух \(e[2]) · Вода \(e[3])",
                           "Fire \(e[0]) · Earth \(e[1]) · Air \(e[2]) · Water \(e[3])"))
            Text(L10n.text("Кардинальные \(m[0]) · Фиксированные \(m[1]) · Мутабельные \(m[2])",
                           "Cardinal \(m[0]) · Fixed \(m[1]) · Mutable \(m[2])"))
            Text(L10n.text("Ян \(p[0]) · Инь \(p[1])", "Yang \(p[0]) · Yin \(p[1])"))
            Text(L10n.text("Угловые \(h[0]) · Последующие \(h[1]) · Падающие \(h[2])",
                           "Angular \(h[0]) · Succedent \(h[1]) · Cadent \(h[2])"))
        }
        .font(.system(size: 10.5))
        .monospacedDigit()
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
    }
}
